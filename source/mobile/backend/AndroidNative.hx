package mobile.backend;

#if android
import android.Tools;
import android.widget.Toast;
import haxe.io.Bytes;
import lime.system.JNI;
#end

#if (android && cpp)
@:cppFileCode('
#include <jni.h>
#include <cstdint>

namespace {
	static JavaVM* sRequiemJavaVM = nullptr;
	static jclass sRequiemBridgeClass = nullptr;
	static jmethodID sDecodeSubsampledMethod = nullptr;

	struct ScopedRequiemJniEnv {
		JNIEnv* env = nullptr;
		bool attached = false;

		ScopedRequiemJniEnv() {
			if (!sRequiemJavaVM) return;
			jint res = sRequiemJavaVM->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
			if (res == JNI_EDETACHED) {
				if (sRequiemJavaVM->AttachCurrentThread(&env, nullptr) == JNI_OK) {
					attached = true;
				} else {
					env = nullptr;
				}
			} else if (res != JNI_OK) {
				env = nullptr;
			}
		}

		~ScopedRequiemJniEnv() {
			if (attached && sRequiemJavaVM) {
				sRequiemJavaVM->DetachCurrentThread();
			}
		}
	};
}

extern "C" __attribute__((visibility("default"))) JNIEXPORT void JNICALL
Java_com_antigwzf_requiemengine_EngineAndroidBridge_nativeInitBridge(JNIEnv* env, jclass clazz) {
	if (!env || !clazz) return;
	JavaVM* vm = nullptr;
	if (env->GetJavaVM(&vm) != JNI_OK || !vm) return;
	sRequiemJavaVM = vm;
	if (sRequiemBridgeClass) {
		env->DeleteGlobalRef(sRequiemBridgeClass);
		sRequiemBridgeClass = nullptr;
	}
	sRequiemBridgeClass = reinterpret_cast<jclass>(env->NewGlobalRef(clazz));
	if (!sRequiemBridgeClass) {
		if (env->ExceptionCheck()) env->ExceptionClear();
		return;
	}
	sDecodeSubsampledMethod = env->GetStaticMethodID(sRequiemBridgeClass, "decodeSubsampled", "([BI)[B");
	if (env->ExceptionCheck()) {
		env->ExceptionClear();
		sDecodeSubsampledMethod = nullptr;
	}
}
')
#end
class AndroidNative
{
	public static function showAlert(title:String, message:String):Bool
	{
		#if android
		try
		{
			// The bridge always marshals this call to Android's UI thread. Sending it
			// through ThreadUtil could leave the dialog queued behind unrelated work
			// and reported success even when that worker later failed.
			return JNI.createStaticMethod('com/antigwzf/requiemengine/EngineAndroidBridge', 'showAlert',
				'(Ljava/lang/String;Ljava/lang/String;)Z', false, true)(title, message);
		}
		catch(e:Dynamic)
		{
			trace('Android alert dispatch failed: $e');
		}
		#end
		return false;
	}

	public static function showToast(message:String, ?long:Bool = false, ?xOffset:Int = 0, ?yOffset:Int = 0):Bool
	{
		if (message == null || message.length == 0)
			return false;

		#if android
		try
		{
			Toast.makeText(message, long ? 1 : 0, -1, xOffset, yOffset);
			return true;
		}
		catch(e:Dynamic)
		{
			trace('Android toast failed: $e');
		}
		#end
		return false;
	}

	public static function showNotification(title:String, message:String, ?channelID:String = 'requiem_engine', ?channelName:String = 'Requiem Engine', ?id:Int = 1):Bool
	{
		#if android
		try
		{
			Tools.showNotification(title, message, channelID, channelName, id);
			return true;
		}
		catch(e:Dynamic)
		{
			trace('Android notification failed: $e');
		}
		#end
		return false;
	}

	public static function getTotalRamMB():Int
	{
		#if android
		try
		{
			var result:Dynamic = PsychJNI.getTotalRamMB();
			if (result != null)
				return Std.int(result);
		}
		catch (e:Dynamic)
		{
			trace('Android total RAM query failed: $e');
		}
		#end
		return -1;
	}

	public static function isArmV7():Bool
	{
		#if (android && HXCPP_ARMV7)
		return true;
		#elseif android
		try
		{
			return PsychJNI.isArmV7() == true;
		}
		catch (e:Dynamic)
		{
			trace('Android ABI query failed: $e');
		}
		#end
		return false;
	}

	#if android
	private static var nativeBridgeInitAttempted:Bool = false;
	private static var nativeBridgeReady:Bool = false;

	private static function ensureNativeBridge():Bool
	{
		if (nativeBridgeReady)
			return true;
		if (nativeBridgeInitAttempted)
			return false;
		nativeBridgeInitAttempted = true;
		try
		{
			var initFn:Dynamic = JNI.createStaticMethod('com/antigwzf/requiemengine/EngineAndroidBridge',
				'initNativeBridge', '()Z', false, true);
			if (initFn != null && initFn() == true)
				nativeBridgeReady = true;
		}
		catch (e:Dynamic)
		{
			trace('Android native JNI bridge init failed: $e');
		}
		return nativeBridgeReady;
	}

	#if cpp
	@:keep
	private static function allocBytes(length:Int):Bytes
	{
		return Bytes.alloc(length);
	}

	@:functionCode('
		if (!sRequiemJavaVM || !sRequiemBridgeClass || !sDecodeSubsampledMethod) return null();
		if (::hx::IsNull(compressed) || ::hx::IsNull(compressed->b) || compressed->length <= 0) return null();
		if (::hx::IsNull(outDims) || outDims->length < 2) return null();

		ScopedRequiemJniEnv scoped;
		JNIEnv* env = scoped.env;
		if (!env) return null();

		int inLen = compressed->length;
		if (compressed->b->length < inLen) return null();

		jbyteArray jInput = env->NewByteArray((jsize)inLen);
		if (!jInput || env->ExceptionCheck()) {
			if (env->ExceptionCheck()) env->ExceptionClear();
			if (jInput) env->DeleteLocalRef(jInput);
			return null();
		}

		env->SetByteArrayRegion(jInput, 0, (jsize)inLen, reinterpret_cast<const jbyte*>(compressed->b->GetBase()));
		if (env->ExceptionCheck()) {
			env->ExceptionClear();
			env->DeleteLocalRef(jInput);
			return null();
		}

		jbyteArray jResult = reinterpret_cast<jbyteArray>(
			env->CallStaticObjectMethod(sRequiemBridgeClass, sDecodeSubsampledMethod, jInput, (jint)sampleSize)
		);
		env->DeleteLocalRef(jInput);

		if (env->ExceptionCheck()) {
			env->ExceptionClear();
			if (jResult) env->DeleteLocalRef(jResult);
			return null();
		}
		if (!jResult) return null();

		jsize outLen = env->GetArrayLength(jResult);
		if (outLen <= 8) {
			env->DeleteLocalRef(jResult);
			return null();
		}

		unsigned char hdr[8];
		env->GetByteArrayRegion(jResult, 0, 8, reinterpret_cast<jbyte*>(hdr));
		if (env->ExceptionCheck()) {
			env->ExceptionClear();
			env->DeleteLocalRef(jResult);
			return null();
		}

		int decodedW = (int)hdr[0] | ((int)hdr[1] << 8) | ((int)hdr[2] << 16) | ((int)hdr[3] << 24);
		int decodedH = (int)hdr[4] | ((int)hdr[5] << 8) | ((int)hdr[6] << 16) | ((int)hdr[7] << 24);
		int64_t expectedBytes = (int64_t)decodedW * (int64_t)decodedH * 4;
		int pixelLen = (int)outLen - 8;
		if (decodedW <= 0 || decodedH <= 0 || expectedBytes != (int64_t)pixelLen) {
			env->DeleteLocalRef(jResult);
			return null();
		}

		::haxe::io::Bytes outBytes = ::mobile::backend::AndroidNative_obj::allocBytes(pixelLen);
		if (::hx::IsNull(outBytes) || ::hx::IsNull(outBytes->b) || outBytes->b->length < pixelLen) {
			env->DeleteLocalRef(jResult);
			return null();
		}

		env->GetByteArrayRegion(jResult, 8, (jsize)pixelLen, reinterpret_cast<jbyte*>(outBytes->b->GetBase()));
		env->DeleteLocalRef(jResult);
		if (env->ExceptionCheck()) {
			env->ExceptionClear();
			return null();
		}

		outDims->Pointer()[0] = decodedW;
		outDims->Pointer()[1] = decodedH;
		return outBytes;
	')
	private static function nativeDecodeSubsampled(compressed:Bytes, sampleSize:Int, outDims:Array<Int>):Bytes
	{
		return null;
	}
	#end

	public static function decodeSubsampledImage(compressedBytes:Bytes, inSampleSize:Int):Null<{bytes:Bytes, width:Int, height:Int}>
	{
		#if cpp
		if (compressedBytes == null || compressedBytes.length == 0)
			return null;
		try
		{
			if (!ensureNativeBridge())
				return null;
			var dims:Array<Int> = [0, 0];
			var pixels:Bytes = nativeDecodeSubsampled(compressedBytes, inSampleSize, dims);
			if (pixels != null && dims[0] > 0 && dims[1] > 0 && pixels.length == dims[0] * dims[1] * 4)
				return {bytes: pixels, width: dims[0], height: dims[1]};
		}
		catch (e:Dynamic)
		{
			trace('Android subsampled image decode failed: $e');
		}
		#end
		return null;
	}
	#end
}
