package backend;

import openfl.display.BitmapData;
import openfl.utils.AssetType;
import openfl.utils.Assets as OpenFlAssets;
import flash.media.Sound;
import haxe.ds.WeakMap;
import haxe.io.Bytes;
import lime.utils.Assets;
#if android
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.utils.UInt8Array;
#end
import lime.media.AudioBuffer;
import lime.media.AudioSource;
import lime.media.vorbis.VorbisFile;
import shaders.ShaderCompatibility;
#if MODS_ALLOWED
import sys.FileSystem;
import sys.io.File;
#end

/**
 * Raw asset I/O for filesystem and bundled assets.
 * Inspired by the loader separation used in P-Slice.
 */
class AssetLoader
{
	#if (lime_vorbis && sys)
	// Weak keys ensure clearing the normal sound cache can still release streamed buffers.
	static final streamedAudioPaths:WeakMap<AudioBuffer, String> = new WeakMap<AudioBuffer, String>();
	static final analyzerAllowed:WeakMap<AudioBuffer, Bool> = new WeakMap<AudioBuffer, Bool>();
	static final analyzerBuffers:WeakMap<AudioBuffer, AnalyzerPreparation> = new WeakMap<AudioBuffer, AnalyzerPreparation>();
	#if target.threaded
	static final analyzerLock:sys.thread.Mutex = new sys.thread.Mutex();
	#end
	static inline final MAX_ANALYZER_BYTES:Int = 64 * 1024 * 1024;
	#end

	#if android
	static final subsampledBitmapMeta:WeakMap<BitmapData, SubsampledBitmapMeta> = new WeakMap<BitmapData, SubsampledBitmapMeta>();
	#if target.threaded
	static final subsampledMetaLock:sys.thread.Mutex = new sys.thread.Mutex();
	#end

	public static function consumeSubsampledMeta(bitmap:BitmapData):Null<SubsampledBitmapMeta>
	{
		if (bitmap == null)
			return null;
		#if target.threaded
		subsampledMetaLock.acquire();
		#end
		var meta:Null<SubsampledBitmapMeta> = subsampledBitmapMeta.get(bitmap);
		if (meta != null)
			subsampledBitmapMeta.remove(bitmap);
		#if target.threaded
		subsampledMetaLock.release();
		#end
		return meta;
	}

	static function recordSubsampledMeta(bitmap:BitmapData, origWidth:Int, origHeight:Int):Void
	{
		if (bitmap == null)
			return;
		#if target.threaded
		subsampledMetaLock.acquire();
		#end
		subsampledBitmapMeta.set(bitmap, {origWidth: origWidth, origHeight: origHeight});
		#if target.threaded
		subsampledMetaLock.release();
		#end
	}

	static function readImageHeaderFromBytes(bytes:Bytes):Null<ImageHeaderSize>
	{
		if (bytes == null || bytes.length < 24)
			return null;

		// PNG: 8-byte signature + IHDR chunk (width at 16..19, height at 20..23 big-endian)
		if (bytes.get(0) == 0x89 && bytes.get(1) == 0x50 && bytes.get(2) == 0x4E && bytes.get(3) == 0x47
			&& bytes.get(4) == 0x0D && bytes.get(5) == 0x0A && bytes.get(6) == 0x1A && bytes.get(7) == 0x0A)
		{
			if (bytes.get(12) == 0x49 && bytes.get(13) == 0x48 && bytes.get(14) == 0x44 && bytes.get(15) == 0x52)
			{
				var w:Int = (bytes.get(16) << 24) | (bytes.get(17) << 16) | (bytes.get(18) << 8) | bytes.get(19);
				var h:Int = (bytes.get(20) << 24) | (bytes.get(21) << 16) | (bytes.get(22) << 8) | bytes.get(23);
				if (w > 0 && h > 0 && w <= 65536 && h <= 65536)
					return {width: w, height: h};
			}
			return null;
		}

		// JPEG: SOI (0xFF 0xD8) followed by SOF markers
		if (bytes.get(0) == 0xFF && bytes.get(1) == 0xD8)
		{
			var pos:Int = 2;
			var len:Int = bytes.length;
			while (pos + 1 < len)
			{
				while (pos < len && bytes.get(pos) != 0xFF)
					pos++;
				while (pos < len && bytes.get(pos) == 0xFF)
					pos++;
				if (pos >= len)
					break;

				var marker:Int = bytes.get(pos++);
				if (marker == 0x00 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8))
					continue;
				if (marker == 0xD9 || marker == 0xDA)
					break;
				if (pos + 2 > len)
					break;

				var segLen:Int = (bytes.get(pos) << 8) | bytes.get(pos + 1);
				if (segLen < 2 || pos + segLen > len)
					break;

				var isSof:Bool = (marker >= 0xC0 && marker <= 0xC3)
					|| (marker >= 0xC5 && marker <= 0xC7)
					|| (marker >= 0xC9 && marker <= 0xCB)
					|| (marker >= 0xCD && marker <= 0xCF);
				if (isSof && segLen >= 7)
				{
					var h:Int = (bytes.get(pos + 3) << 8) | bytes.get(pos + 4);
					var w:Int = (bytes.get(pos + 5) << 8) | bytes.get(pos + 6);
					if (w > 0 && h > 0 && w <= 65536 && h <= 65536)
						return {width: w, height: h};
					return null;
				}
				pos += segLen;
			}
		}

		return null;
	}

	#if MODS_ALLOWED
	static function readImageHeaderFromFile(path:String):Null<ImageHeaderSize>
	{
		var input:sys.io.FileInput = null;
		try
		{
			input = File.read(path, true);
			var buf:Bytes = Bytes.alloc(24);
			var got:Int = input.readBytes(buf, 0, 24);
			if (got < 24)
			{
				input.close();
				return null;
			}
			// PNG header fits completely in the first 24 bytes
			if (buf.get(0) == 0x89 && buf.get(1) == 0x50)
			{
				input.close();
				return readImageHeaderFromBytes(buf);
			}
			// JPEG: read up to 64 KB to locate SOF marker
			if (buf.get(0) == 0xFF && buf.get(1) == 0xD8)
			{
				var fileSize:Int = FileSystem.stat(path).size;
				var readSize:Int = Std.int(Math.min(fileSize, 65536));
				var jpgBuf:Bytes = Bytes.alloc(readSize);
				jpgBuf.blit(0, buf, 0, 24);
				var offset:Int = 24;
				while (offset < readSize)
				{
					var chunk:Int = input.readBytes(jpgBuf, offset, readSize - offset);
					if (chunk <= 0)
						break;
					offset += chunk;
				}
				input.close();
				return readImageHeaderFromBytes(jpgBuf);
			}
			input.close();
		}
		catch (_:Dynamic)
		{
			if (input != null)
				try input.close() catch (_:Dynamic) {}
		}
		return null;
	}
	#end

	static function computeSampleSize(width:Int, height:Int, maxTexSize:Int):Int
	{
		var sampleSize:Int = 1;
		while ((width / sampleSize) > maxTexSize || (height / sampleSize) > maxTexSize)
			sampleSize <<= 1;
		return sampleSize;
	}

	static function decodeSubsampledFromBytes(bytes:Bytes, origWidth:Int, origHeight:Int, maxTexSize:Int, path:String):BitmapData
	{
		if (bytes == null || bytes.length == 0)
			return null;

		var sampleSize:Int = computeSampleSize(origWidth, origHeight, maxTexSize);
		if (sampleSize <= 1)
			return null;

		try
		{
			var decoded = mobile.backend.AndroidNative.decodeSubsampledImage(bytes, sampleSize);
			if (decoded == null || decoded.bytes == null || decoded.width <= 0 || decoded.height <= 0)
				return null;

			var imgBuffer:ImageBuffer = new ImageBuffer(UInt8Array.fromBytes(decoded.bytes), decoded.width, decoded.height, 32, PixelFormat.RGBA32);
			imgBuffer.premultiplied = true;
			imgBuffer.transparent = true;
			var img:Image = new Image(imgBuffer, 0, 0, decoded.width, decoded.height);
			var bmp:BitmapData = BitmapData.fromImage(img);
			if (bmp == null || bmp.width <= 0 || bmp.height <= 0)
				return null;

			recordSubsampledMeta(bmp, origWidth, origHeight);
			trace('[Textura reducida al decodificar] $path: ${origWidth}x${origHeight} -> ${bmp.width}x${bmp.height} (inSampleSize $sampleSize)');
			return bmp;
		}
		catch (e:Dynamic)
		{
			trace('Subsampled decode fallback for $path: $e');
		}
		return null;
	}
	#end

	static inline function lockAnalyzer():Void
	{
		#if (lime_vorbis && sys && target.threaded)
		analyzerLock.acquire();
		#end
	}

	static inline function unlockAnalyzer():Void
	{
		#if (lime_vorbis && sys && target.threaded)
		analyzerLock.release();
		#end
	}

	public static function exists(path:String, type:AssetType):Bool
	{
		if (path == null || path.length == 0)
			return false;

		#if MODS_ALLOWED
		try
		{
			if (FileSystem.exists(path))
				return true;
		}
		catch (_:Dynamic)
		{
		}
		#end
		try
		{
			return OpenFlAssets.exists(path, type);
		}
		catch (_:Dynamic)
		{
		}
		return false;
	}

	public static function loadText(path:String):String
	{
		if (path == null || path.length == 0)
			return null;

		var text:String = null;
		#if MODS_ALLOWED
		try
		{
			if (FileSystem.exists(path))
				text = File.getContent(path);
		}
		catch (_:Dynamic)
		{
		}
		#end
		if (text != null)
			return maybeAdaptShaderText(path, text);

		try
		{
			if (OpenFlAssets.exists(path, TEXT))
				text = Assets.getText(path);
		}
		catch (_:Dynamic)
		{
		}
		return maybeAdaptShaderText(path, text);
	}

	static function maybeAdaptShaderText(path:String, text:String):String
	{
		if (text == null)
			return null;

		var normalized:String = path.replace("\\", "/");
		if (normalized.indexOf("/shaders/") == -1)
			return text;

		var stage:String = StringTools.endsWith(normalized.toLowerCase(), ".vert") ? "vertex" : "fragment";
		var shaderName:String = normalized;
		var slash:Int = shaderName.lastIndexOf("/");
		if (slash != -1)
			shaderName = shaderName.substr(slash + 1);
		var dot:Int = shaderName.lastIndexOf(".");
		if (dot != -1)
			shaderName = shaderName.substr(0, dot);

		return ShaderCompatibility.adaptRuntimeShaderCode(text, shaderName, stage);
	}

	public static function loadBitmap(path:String):BitmapData
	{
		if (path == null || path.length == 0)
			return null;

		#if android
		var canSubsample:Bool = (ClientPrefs.data != null && ClientPrefs.data.downscaleLargeTextures);
		var maxTexSize:Int = (ClientPrefs.data != null && ClientPrefs.data.lowEndMode) ? 2048 : 4096;
		#end

		#if MODS_ALLOWED
		try
		{
			if (FileSystem.exists(path))
			{
				#if android
				if (canSubsample)
				{
					var header:Null<ImageHeaderSize> = readImageHeaderFromFile(path);
					if (header != null && (header.width > maxTexSize || header.height > maxTexSize))
					{
						var fileBytes:Bytes = File.getBytes(path);
						var subsampled:BitmapData = decodeSubsampledFromBytes(fileBytes, header.width, header.height, maxTexSize, path);
						fileBytes = null;
						if (subsampled != null)
							return subsampled;
					}
				}
				#end
				return BitmapData.fromFile(path);
			}
		}
		catch (_:Dynamic)
		{
		}
		#end
		try
		{
			if (OpenFlAssets.exists(path, IMAGE))
			{
				#if android
				if (canSubsample)
				{
					var assetBytes:Bytes = Assets.getBytes(path);
					if (assetBytes == null)
					{
						var openflBytes = OpenFlAssets.getBytes(path);
						if (openflBytes != null)
							assetBytes = openflBytes;
					}
					if (assetBytes != null)
					{
						var header:Null<ImageHeaderSize> = readImageHeaderFromBytes(assetBytes);
						if (header != null && (header.width > maxTexSize || header.height > maxTexSize))
						{
							var subsampled:BitmapData = decodeSubsampledFromBytes(assetBytes, header.width, header.height, maxTexSize, path);
							if (subsampled != null)
								return subsampled;
						}
						var fullImg:Image = Image.fromBytes(assetBytes);
						if (fullImg != null)
						{
							var decodedBmp:BitmapData = BitmapData.fromImage(fullImg);
							if (decodedBmp != null && decodedBmp.width > 0 && decodedBmp.height > 0)
								return decodedBmp;
						}
					}
				}
				#end
				return OpenFlAssets.getBitmapData(path);
			}
		}
		catch (_:Dynamic)
		{
		}
		return null;
	}

	public static function loadSound(path:String):Sound
	{
		if (path == null || path.length == 0)
			return null;

		#if MODS_ALLOWED
		try
		{
			if (FileSystem.exists(path))
				return Sound.fromFile(path);
		}
		catch (_:Dynamic)
		{
		}
		#end
		try
		{
			if (OpenFlAssets.exists(path, SOUND))
				return OpenFlAssets.getSound(path);
		}
		catch (_:Dynamic)
		{
		}
		return null;
	}

	/** Upload decoded playback PCM during the loading screen, on the audio-context thread. */
	public static function warmAudio(sound:Sound):Void
	{
		#if (lime_openal && !html5 && !flash)
		if (sound == null) return;
		@:privateAccess var buffer = sound.__buffer;
		if (buffer == null || buffer.data == null) return;
		@:privateAccess if (buffer.__srcBuffer != null) return;
		var warmup = new AudioSource(buffer);
		warmup.dispose();
		#end
	}

	/** Keeps long OGG tracks compressed and streamable for native tempo processing. */
	public static function loadStreamedSound(path:String):Sound
	{
		#if (lime_vorbis && sys && !mobile)
		if (path != null && path.length > 0)
		{
			try
			{
				if (sys.FileSystem.exists(path))
				{
					// Some older mods store a Theora video and Vorbis audio in the same
					// .ogg container. Lime's streaming reader can open it, but may stall
					// once playback starts. The regular decoder handles these legacy files.
					if (hasTheoraStream(path))
						return loadSound(path);

					var vorbis = VorbisFile.fromFile(path);
					if (vorbis != null)
					{
						var buffer:AudioBuffer = AudioBuffer.fromVorbisFile(vorbis);
						if (buffer != null)
						{
							var maxFrames = Std.int(MAX_ANALYZER_BYTES / Math.max(1, buffer.channels * (buffer.bitsPerSample / 8)));
							var allowed = haxe.Int64.compare(vorbis.pcmTotal(), haxe.Int64.ofInt(maxFrames)) <= 0;
							lockAnalyzer();
							streamedAudioPaths.set(buffer, path);
							analyzerAllowed.set(buffer, allowed);
							unlockAnalyzer();
							return Sound.fromAudioBuffer(buffer);
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return loadSound(path);
	}

	/**
	 * Returns an audio source that funkin.vis can inspect safely.
	 *
	 * Lime keeps streamed Vorbis tracks in a decoder, so their `AudioBuffer.data` is null.
	 * funkin.vis expects decoded PCM there. Keep playback streamed, but decode a separate,
	 * non-playing CPU buffer prepared during loading. Never decode a song here.
	 */
	public static function analyzerSource(source:AudioSource):AudioSource
	{
		if (source == null || source.buffer == null)
			return null;

		#if web
		return source;
		#else
		if (source.buffer.data != null)
			return source;

		#if (lime_vorbis && sys)
		lockAnalyzer();
		var preparation = analyzerBuffers.get(source.buffer);
		var decoded = preparation != null ? preparation.decoded : null;
		unlockAnalyzer();
		if (decoded != null)
		{
			// Passing decoded PCM to the constructor would upload the entire track
			// to OpenAL, although this source is only used to read samples.
			var analysis = new AudioSource();
			analysis.buffer = decoded;
			return analysis;
		}
		#if target.threaded
		if (preparation == null)
			beginAnalyzerPreparation(source.buffer, true);
		#end
		#end

		return null;
		#end
	}

	/** Called from a loading worker, before playback starts. */
	public static function prepareAnalyzer(sound:Sound):Void
	{
		#if (lime_vorbis && sys)
		if (sound != null)
		{
			@:privateAccess var buffer = sound.__buffer;
			beginAnalyzerPreparation(buffer, false);
		}
		#end
	}

	/** Returns PCM suitable for visualization without replacing the streamed playback buffer. */
	public static function analyzerBuffer(sound:Sound):AudioBuffer
	{
		if (sound == null)
			return null;
		@:privateAccess var buffer:AudioBuffer = sound.__buffer;
		if (buffer == null || buffer.data != null)
			return buffer;

		#if (lime_vorbis && sys)
		lockAnalyzer();
		var preparation = analyzerBuffers.get(buffer);
		var decoded = preparation != null ? preparation.decoded : null;
		unlockAnalyzer();
		if (decoded != null)
			return decoded;
		if (preparation == null)
			beginAnalyzerPreparation(buffer, true);
		#end
		return null;
	}

	public static function isAnalyzerPreparationFinished(buffer:AudioBuffer):Bool
	{
		if (buffer == null || buffer.data != null) return true;
		#if (lime_vorbis && sys)
		lockAnalyzer();
		var preparation = analyzerBuffers.get(buffer);
		var finished = preparation != null && preparation.finished;
		unlockAnalyzer();
		return finished;
		#else
		return true;
		#end
	}

	#if (lime_vorbis && sys)
	static function beginAnalyzerPreparation(buffer:AudioBuffer, asynchronous:Bool):Void
	{
		if (buffer == null || buffer.data != null) return;
		lockAnalyzer();
		if (analyzerBuffers.exists(buffer))
		{
			unlockAnalyzer();
			return;
		}
		var path = streamedAudioPaths.get(buffer);
		if (analyzerAllowed.get(buffer) != true) path = null;
		var preparation:AnalyzerPreparation = {decoded: null, finished: path == null};
		analyzerBuffers.set(buffer, preparation);
		unlockAnalyzer();
		if (path == null) return;
		var decode = () ->
		{
			var decoded:AudioBuffer = null;
			try
			{
				// Bound the additional PCM cache instead of doubling an arbitrary long track.
				decoded = AudioBuffer.fromFile(path);
			}
			catch (_:Dynamic) {}
			if (decoded != null && (decoded.data == null || decoded.data.length > MAX_ANALYZER_BYTES))
			{
				decoded.dispose();
				decoded = null;
			}
			lockAnalyzer();
			preparation.decoded = decoded;
			preparation.finished = true;
			unlockAnalyzer();
		};
		#if target.threaded
		if (asynchronous)
			ThreadUtil.execAsync(decode);
		else
		#end
			decode();
	}
	#end

	#if sys
	static function hasTheoraStream(path:String):Bool
	{
		var input:sys.io.FileInput = null;
		try
		{
			var size:Int = Std.int(Math.min(sys.FileSystem.stat(path).size, 65536));
			input = sys.io.File.read(path, true);
			var header:haxe.io.Bytes = input.read(size);
			input.close();
			var signature:haxe.io.Bytes = haxe.io.Bytes.ofString('theora');
			for (offset in 0...(header.length - signature.length + 1))
			{
				var matches:Bool = true;
				for (index in 0...signature.length)
					if (header.get(offset + index) != signature.get(index))
					{
						matches = false;
						break;
					}
				if (matches)
					return true;
			}
			return false;
		}
		catch (_:Dynamic)
		{
			if (input != null)
				try input.close() catch (_:Dynamic) {}
			return false;
		}
	}
	#end
}

#if (lime_vorbis && sys)
private typedef AnalyzerPreparation = {decoded:Null<AudioBuffer>, finished:Bool};
#end

#if android
private typedef ImageHeaderSize = {width:Int, height:Int};
typedef SubsampledBitmapMeta = {origWidth:Int, origHeight:Int};
#end

