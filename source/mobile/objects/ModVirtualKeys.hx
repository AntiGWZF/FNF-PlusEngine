package mobile.objects;

import backend.AssetLoader;
import backend.ClientPrefs;
import backend.MusicBeatState;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import mobile.backend.MobileData;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.events.KeyboardEvent;
import openfl.geom.Matrix;
import states.PlayState;

/**
 * Escanea los scripts activos (Lua y HScript) de una canción y crea botones táctiles
 * automáticos que envían KeyboardEvent reales al stage para teclas extra de mods.
 */
class ModVirtualKeys extends FlxSpriteGroup
{
	static inline final MAX_KEYS:Int = 4;

	static final BUTTON_COLORS:Array<Int> = [
		0xFFFFB703,
		0xFF9B5DE5,
		0xFF00BBF9,
		0xFFF15BB5
	];

	// Detecta si el mod ya crea o maneja sus propios controles móviles
	static final MOBILE_CONTROLS_REGEX:EReg = ~/\b(?:addVirtualPad|removeVirtualPad|virtualPad(?:JustPressed|Pressed|Released)|addTouchPad|removeTouchPad|addTouchPadCamera|touchPad(?:JustPressed|Pressed|JustReleased|Released)|addMobileControls|addHitbox|makeLuaTouchPad|addLuaTouchPad|extraButton(?:JustPressed|Pressed|JustReleased|Released)|touch(?:JustPressed|Pressed|JustReleased|Released)Object(?:Complex)?|FlxVirtualPad)\b/;

	static final LUA_KEY_REGEX:EReg = ~/\bkeyboard(?:JustPressed|Pressed|Released)\s*\(\s*['"]([A-Za-z0-9_]+)['"]\s*\)/g;
	static final FLX_KEY_PROP_REGEX:EReg = ~/\b(?:FlxG\.)?keys\.(?:justPressed|pressed|justReleased)\.([A-Za-z0-9_]+)\b/g;
	static final FLX_KEY_ANY_REGEX:EReg = ~/\bFlxG\.keys\.anyJustPressed\s*\(\s*\[([^\]]+)\]\s*\)/g;

	var keyEntries:Array<VirtualKeyEntry> = [];
	var followTarget:MobileInputManager = null;

	public static function tryCreateForPlayState(play:PlayState):ModVirtualKeys
	{
		if (play == null || ClientPrefs.data == null || !ClientPrefs.data.autoModButtons)
			return null;

		if (!Controls.instance.mobileC || play.mobileControls == null || play.mobileControls.instance == null)
			return null;

		// Si el mod ya creó un TouchPad por Lua, no duplicar controles
		if (play.luaTouchPad != null)
			return null;

		var scriptPaths:Array<String> = collectActiveScriptPaths(play);
		if (scriptPaths.length == 0)
			return null;

		var scriptTexts:Array<String> = [];
		for (path in scriptPaths)
		{
			var raw:String = AssetLoader.loadText(path);
			if (raw == null || raw.length == 0)
				continue;

			var cleaned:String = stripComments(raw, path.toLowerCase().endsWith('.lua'));
			if (MOBILE_CONTROLS_REGEX.match(cleaned))
				return null; // El mod ya tiene sus propios controles móviles

			scriptTexts.push(cleaned);
		}

		if (scriptTexts.length == 0)
			return null;

		var detected:Array<DetectedKey> = detectModKeys(scriptTexts);
		if (detected.length == 0)
			return null;

		var songLabel:String = (PlayState.SONG != null && PlayState.SONG.song != null) ? PlayState.SONG.song : 'unknown';
		var tracedNames:Array<String> = [for (k in detected) k.name];
		trace('[Teclas virtuales] $songLabel: ${tracedNames.join(", ")}');

		return new ModVirtualKeys(play, detected);
	}

	static function collectActiveScriptPaths(play:PlayState):Array<String>
	{
		var paths:Array<String> = [];
		var seen:Map<String, Bool> = new Map<String, Bool>();

		inline function addPath(p:String):Void
		{
			if (p == null)
				return;
			var trimmed:String = p.trim();
			if (trimmed.length == 0 || seen.exists(trimmed))
				return;
			seen.set(trimmed, true);
			paths.push(trimmed);
		}

		#if LUA_ALLOWED
		if (play.luaArray != null)
		{
			for (lua in play.luaArray)
				if (lua != null)
					addPath(lua.scriptName);
		}
		if (MusicBeatState.globalLuaScript != null)
			addPath(MusicBeatState.globalLuaScript.scriptName);
		#end

		#if HSCRIPT_ALLOWED
		if (play.hscriptArray != null)
		{
			for (script in play.hscriptArray)
			{
				if (script != null)
				{
					var p:String = (script.filePath != null && script.filePath.length > 0) ? script.filePath : @:privateAccess script.origin;
					addPath(p);
				}
			}
		}
		if (MusicBeatState.globalScript != null)
		{
			var gp:String = (MusicBeatState.globalScript.filePath != null && MusicBeatState.globalScript.filePath.length > 0)
				? MusicBeatState.globalScript.filePath
				: @:privateAccess MusicBeatState.globalScript.origin;
			addPath(gp);
		}
		#end

		return paths;
	}

	static function stripComments(src:String, isLua:Bool):String
	{
		var text:String = src;
		if (isLua)
		{
			text = ~/--\[\[[\s\S]*?\]\]/g.replace(text, ' ');
			text = ~/^\s*--[^\r\n]*/gm.replace(text, '');
		}
		else
		{
			text = ~/\/\*[\s\S]*?\*\//g.replace(text, ' ');
			text = ~/^\s*\/\/[^\r\n]*/gm.replace(text, '');
		}
		return text;
	}

	static function buildIgnoredKeys():Map<Int, Bool>
	{
		var ignored:Map<Int, Bool> = new Map<Int, Bool>();

		inline function ignoreKey(k:FlxKey):Void
		{
			if (k != FlxKey.NONE)
				ignored.set(cast k, true);
		}

		// SPACE (ya es el botón extra S), flechas, navegación y debug
		for (k in [
			FlxKey.SPACE,
			FlxKey.LEFT, FlxKey.DOWN, FlxKey.UP, FlxKey.RIGHT,
			FlxKey.ENTER, FlxKey.ESCAPE, FlxKey.BACKSPACE, FlxKey.TAB,
			FlxKey.SEVEN, FlxKey.EIGHT,
			FlxKey.F1, FlxKey.F2, FlxKey.F3, FlxKey.F4,
			FlxKey.F5, FlxKey.F6, FlxKey.F7, FlxKey.F8,
			FlxKey.F9, FlxKey.F10, FlxKey.F11, FlxKey.F12
		])
			ignoreKey(k);

		// Teclas de notas del jugador configuradas en ClientPrefs
		if (ClientPrefs.keyBinds != null)
		{
			for (bindName in ['note_left', 'note_down', 'note_up', 'note_right'])
			{
				var binds:Array<FlxKey> = ClientPrefs.keyBinds.get(bindName);
				if (binds != null)
					for (k in binds)
						ignoreKey(k);
			}
		}

		return ignored;
	}

	static function normalizeKeyName(raw:String):String
	{
		if (raw == null)
			return '';
		var name:String = raw.trim().toUpperCase();
		return switch (name)
		{
			case 'CTRL': 'CONTROL';
			case 'ESC': 'ESCAPE';
			case 'RETURN': 'ENTER';
			case '0': 'ZERO';
			case '1': 'ONE';
			case '2': 'TWO';
			case '3': 'THREE';
			case '4': 'FOUR';
			case '5': 'FIVE';
			case '6': 'SIX';
			case '7': 'SEVEN';
			case '8': 'EIGHT';
			case '9': 'NINE';
			default: name;
		};
	}

	static function detectModKeys(scriptTexts:Array<String>):Array<DetectedKey>
	{
		var ignored:Map<Int, Bool> = buildIgnoredKeys();
		var counts:Map<Int, DetectedKey> = new Map<Int, DetectedKey>();
		var orderCounter:Int = 0;

		inline function recordToken(rawToken:String):Void
		{
			var name:String = normalizeKeyName(rawToken);
			if (name.length == 0)
				return;

			var flxKey:FlxKey = FlxKey.fromString(name);
			if (flxKey == FlxKey.NONE || flxKey == FlxKey.ANY)
				return;

			var code:Int = cast flxKey;
			if (ignored.exists(code))
				return;

			var existing:DetectedKey = counts.get(code);
			if (existing != null)
				existing.count++;
			else
				counts.set(code, {name: name, keyCode: code, count: 1, order: orderCounter++});
		}

		for (text in scriptTexts)
		{
			// 1) keyboardJustPressed('X'), keyboardPressed('X'), keyboardReleased('X')
			var pos:Int = 0;
			while (LUA_KEY_REGEX.matchSub(text, pos))
			{
				recordToken(LUA_KEY_REGEX.matched(1));
				var p = LUA_KEY_REGEX.matchedPos();
				pos = p.pos + p.len;
			}

			// 2) FlxG.keys.justPressed.X, FlxG.keys.pressed.X, FlxG.keys.justReleased.X (y keys.* en getPropertyFromClass)
			pos = 0;
			while (FLX_KEY_PROP_REGEX.matchSub(text, pos))
			{
				recordToken(FLX_KEY_PROP_REGEX.matched(1));
				var p = FLX_KEY_PROP_REGEX.matchedPos();
				pos = p.pos + p.len;
			}

			// 3) FlxG.keys.anyJustPressed([X, ...])
			pos = 0;
			while (FLX_KEY_ANY_REGEX.matchSub(text, pos))
			{
				var inner:String = FLX_KEY_ANY_REGEX.matched(1);
				if (inner != null)
				{
					for (part in inner.split(','))
					{
						var token:String = part.trim();
						if (token.startsWith('FlxKey.'))
							token = token.substr('FlxKey.'.length);
						token = token.replace("'", '').replace('"', '').trim();
						if (~/^[A-Za-z0-9_]+$/.match(token))
							recordToken(token);
					}
				}
				var p = FLX_KEY_ANY_REGEX.matchedPos();
				pos = p.pos + p.len;
			}
		}

		var list:Array<DetectedKey> = [for (entry in counts) entry];
		list.sort(function(a:DetectedKey, b:DetectedKey):Int
		{
			if (b.count != a.count)
				return b.count - a.count;
			return a.order - b.order;
		});

		if (list.length > MAX_KEYS)
			list = list.slice(0, MAX_KEYS);

		return list;
	}

	static function displayLabelForKey(name:String):String
	{
		return switch (name)
		{
			case 'CONTROL': 'CTRL';
			case 'CAPSLOCK': 'CAPS';
			case 'ZERO': '0';
			case 'ONE': '1';
			case 'TWO': '2';
			case 'THREE': '3';
			case 'FOUR': '4';
			case 'FIVE': '5';
			case 'SIX': '6';
			case 'SEVEN': '7';
			case 'EIGHT': '8';
			case 'NINE': '9';
			default: name;
		};
	}

	static function charCodeForKey(keyCode:Int):Int
	{
		// Letras A-Z y dígitos 0-9 llevan su charCode ASCII; modificadores (SHIFT, CTRL, ALT...) llevan 0
		if ((keyCode >= 65 && keyCode <= 90) || (keyCode >= 48 && keyCode <= 57))
			return keyCode;
		return 0;
	}

	public function new(play:PlayState, keys:Array<DetectedKey>)
	{
		super();

		followTarget = play.mobileControls.instance;
		final isSonicHitbox:Bool = (MobileData.mode == 3
			&& ClientPrefs.data.hitboxType == "Sonic (Arrows)"
			&& Std.isOfType(play.mobileControls, Hitbox));

		if (isSonicHitbox)
		{
			var hitbox:Hitbox = cast play.mobileControls;
			var area = hitbox.reserveCenterGapForModKeys(keys.length);
			final spacing:Int = 8;
			var availH:Int = area.height - spacing * (keys.length + 1);
			var btnH:Int = Std.int(Math.min(160, Math.max(72, availH / keys.length)));
			var totalH:Int = btnH * keys.length + spacing * (keys.length - 1);
			var startY:Float = area.y + Math.max(spacing, (area.height - totalH) * 0.5);

			for (i in 0...keys.length)
			{
				var k:DetectedKey = keys[i];
				var btnY:Float = startY + i * (btnH + spacing);
				var color:Int = BUTTON_COLORS[i % BUTTON_COLORS.length];
				var btn:TouchButton = createKeyButton(area.x, btnY, area.width, btnH, color, k);
				add(btn);
			}
		}
		else
		{
			// Columna en el borde superior derecho
			final btnW:Int = 116;
			final btnH:Int = 84;
			final spacing:Int = 10;
			final marginRight:Int = 16;
			final startX:Float = FlxG.width - btnW - marginRight;
			final startY:Float = 18;

			for (i in 0...keys.length)
			{
				var k:DetectedKey = keys[i];
				var btnY:Float = startY + i * (btnH + spacing);
				var color:Int = BUTTON_COLORS[i % BUTTON_COLORS.length];
				var btn:TouchButton = createKeyButton(startX, btnY, btnW, btnH, color, k);
				add(btn);
			}
		}

		scrollFactor.set();
		if (play.mobileControlsCam != null)
			cameras = [play.mobileControlsCam];
	}

	function createKeyButton(x:Float, y:Float, width:Int, height:Int, color:Int, keyInfo:DetectedKey):TouchButton
	{
		final isHidden:Bool = (ClientPrefs.data.hitboxType == "Hidden");
		final baseAlpha:Float = Math.max(0.1, ClientPrefs.data.controlsAlpha);
		final idleBgAlpha:Float = isHidden ? 0.00001 : Math.max(0.16, baseAlpha * 0.42);
		final idleLabelAlpha:Float = isHidden ? Math.max(0.25, baseAlpha * 0.5) : baseAlpha;
		final pressedBgAlpha:Float = isHidden ? Math.max(0.2, baseAlpha * 0.5) : baseAlpha;
		final pressedLabelAlpha:Float = Math.min(1.0, baseAlpha + 0.35);

		var btn:TouchButton = new TouchButton(x, y);
		btn.statusAlphas = [];
		btn.statusIndicatorType = NONE;
		btn.loadGraphic(createButtonGraphic(width, height));
		btn.color = color;

		var labelStr:String = displayLabelForKey(keyInfo.name);
		var fontSize:Int = labelStr.length <= 2 ? 36 : (labelStr.length <= 5 ? 26 : 20);
		var labelTxt:FlxText = new FlxText(0, 0, width - 12, labelStr, fontSize);
		labelTxt.setFormat(Paths.font("vcr.ttf"), fontSize, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		labelTxt.borderSize = 2;
		labelTxt.antialiasing = ClientPrefs.data.antialiasing;
		labelTxt.drawFrame(true);

		btn.label = labelTxt;
		btn.canChangeLabelAlpha = false;
		btn.immovable = btn.multiTouch = true;
		btn.solid = btn.moves = false;
		btn.antialiasing = ClientPrefs.data.antialiasing;
		btn.alpha = idleBgAlpha;
		btn.label.alpha = idleLabelAlpha;
		#if FLX_DEBUG
		btn.ignoreDrawDebug = true;
		#end

		var entry:VirtualKeyEntry = {
			button: btn,
			keyCode: keyInfo.keyCode,
			charCode: charCodeForKey(keyInfo.keyCode),
			pressed: false
		};
		keyEntries.push(entry);

		var bgTween:FlxTween = null;
		var labelTween:FlxTween = null;

		btn.onDown.callback = function()
		{
			if (!entry.pressed)
			{
				entry.pressed = true;
				dispatchKey(KeyboardEvent.KEY_DOWN, entry.charCode, entry.keyCode);
			}

			if (bgTween != null)
				bgTween.cancel();
			if (labelTween != null)
				labelTween.cancel();

			bgTween = FlxTween.tween(btn, {alpha: pressedBgAlpha}, 0.03, {
				ease: FlxEase.circOut,
				onComplete: (_) -> bgTween = null
			});
			labelTween = FlxTween.tween(btn.label, {alpha: pressedLabelAlpha}, 0.03, {
				ease: FlxEase.circOut,
				onComplete: (_) -> labelTween = null
			});
		};

		btn.onOut.callback = btn.onUp.callback = function()
		{
			if (entry.pressed)
			{
				entry.pressed = false;
				dispatchKey(KeyboardEvent.KEY_UP, entry.charCode, entry.keyCode);
			}

			if (bgTween != null)
				bgTween.cancel();
			if (labelTween != null)
				labelTween.cancel();

			bgTween = FlxTween.tween(btn, {alpha: idleBgAlpha}, 0.08, {
				ease: FlxEase.circInOut,
				onComplete: (_) -> bgTween = null
			});
			labelTween = FlxTween.tween(btn.label, {alpha: idleLabelAlpha}, 0.08, {
				ease: FlxEase.circInOut,
				onComplete: (_) -> labelTween = null
			});
		};

		return btn;
	}

	function createButtonGraphic(width:Int, height:Int):FlxGraphic
	{
		var shape:Shape = new Shape();

		if (ClientPrefs.data.hitboxType == "No Gradient")
		{
			var matrix:Matrix = new Matrix();
			matrix.createGradientBox(width, height, 0, 0, 0);
			shape.graphics.beginGradientFill(RADIAL, [0xFFFFFF, 0xFFFFFF], [0.15, 0.85], [40, 255], matrix, PAD, RGB, 0);
			shape.graphics.drawRect(0, 0, width, height);
			shape.graphics.endFill();
		}
		else if (ClientPrefs.data.hitboxType == "No Gradient (Old)")
		{
			shape.graphics.beginFill(0xFFFFFF, 0.15);
			shape.graphics.lineStyle(8, 0xFFFFFF, 1);
			shape.graphics.drawRect(4, 4, width - 8, height - 8);
			shape.graphics.endFill();
		}
		else if (ClientPrefs.data.hitboxType == "Sonic (Arrows)")
		{
			// Mismo estilo plano que las barras del hitbox Sonic: relleno sólido y una línea arriba
			shape.graphics.beginFill(0xFFFFFF, 0.75);
			shape.graphics.drawRect(2, 2, width - 4, height - 4);
			shape.graphics.endFill();
			shape.graphics.beginFill(0xFFFFFF, 1);
			shape.graphics.drawRect(2, 2, width - 4, 4);
			shape.graphics.endFill();
		}
		else // Gradient / Hidden
		{
			shape.graphics.lineStyle(3, 0xFFFFFF, 1);
			shape.graphics.drawRect(0, 0, width, height);
			shape.graphics.lineStyle(0, 0, 0);
			shape.graphics.beginGradientFill(RADIAL, [0xFFFFFF, FlxColor.TRANSPARENT], [0.8, 0.15], [0, 255], null, null, null, 0.5);
			shape.graphics.drawRect(3, 3, width - 6, height - 6);
			shape.graphics.endFill();
		}

		var bitmap:BitmapData = new BitmapData(width, height, true, 0);
		bitmap.draw(shape);
		return FlxG.bitmap.add(bitmap);
	}

	static function dispatchKey(eventType:String, charCode:Int, keyCode:Int):Void
	{
		if (FlxG.stage == null)
			return;
		try
		{
			FlxG.stage.dispatchEvent(new KeyboardEvent(eventType, true, false, charCode, keyCode));
		}
		catch (e:Dynamic)
		{
			trace('[Teclas virtuales] Error al enviar evento de teclado ($keyCode): $e');
		}
	}

	public function releaseAllKeys():Void
	{
		if (keyEntries == null)
			return;
		for (entry in keyEntries)
		{
			if (entry != null && entry.pressed)
			{
				entry.pressed = false;
				dispatchKey(KeyboardEvent.KEY_UP, entry.charCode, entry.keyCode);
			}
		}
	}

	override public function update(elapsed:Float):Void
	{
		if (followTarget != null && visible != followTarget.visible)
		{
			visible = followTarget.visible;
			if (!visible)
				releaseAllKeys();
		}
		super.update(elapsed);
	}

	override public function destroy():Void
	{
		releaseAllKeys();
		keyEntries = null;
		followTarget = null;
		super.destroy();
	}
}

private typedef DetectedKey =
{
	var name:String;
	var keyCode:Int;
	var count:Int;
	var order:Int;
}

private typedef VirtualKeyEntry =
{
	var button:TouchButton;
	var keyCode:Int;
	var charCode:Int;
	var pressed:Bool;
}
