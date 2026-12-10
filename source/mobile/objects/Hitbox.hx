package mobile.objects;

import openfl.display.BitmapData;
import openfl.display.Shape;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxSignal.FlxTypedSignal;
import openfl.geom.Matrix;
import mobile.backend.MobileScaleMode;

/**
 * A zone with 4 hint's (A hitbox).
 * It's really easy to customize the layout.
 *
 * @author: Karim Akra and Homura Akemi (HomuHomu833)
 */
class Hitbox extends MobileInputManager implements IMobileControls
{
	public var buttonLeft:TouchButton = new TouchButton(0, 0, [MobileInputID.HITBOX_LEFT, MobileInputID.NOTE_LEFT]);
	public var buttonDown:TouchButton = new TouchButton(0, 0, [MobileInputID.HITBOX_DOWN, MobileInputID.NOTE_DOWN]);
	public var buttonUp:TouchButton = new TouchButton(0, 0, [MobileInputID.HITBOX_UP, MobileInputID.NOTE_UP]);
	public var buttonRight:TouchButton = new TouchButton(0, 0, [MobileInputID.HITBOX_RIGHT, MobileInputID.NOTE_RIGHT]);
	public var buttonExtra:TouchButton = new TouchButton(0, 0, [MobileInputID.EXTRA_1]);
	public var buttonExtra2:TouchButton = new TouchButton(0, 0, [MobileInputID.EXTRA_2]);

	public var instance:MobileInputManager;
	public var onButtonDown:FlxTypedSignal<TouchButton->Void> = new FlxTypedSignal<TouchButton->Void>();
	public var onButtonUp:FlxTypedSignal<TouchButton->Void> = new FlxTypedSignal<TouchButton->Void>();

	var storedButtonsIDs:Map<String, Array<MobileInputID>> = new Map<String, Array<MobileInputID>>();

	/**
	 * Create the zone.
	 * @param extraMode Extra buttons mode (SINGLE, DOUBLE, or NONE)
	 * @param arrowsLayout Use V-Slice style centered arrows layout
	 */
	public function new(?extraMode:ExtraActions = NONE, ?arrowsLayout:Bool = false)
	{
		super();

		for (button in Reflect.fields(this))
		{
			var field = Reflect.field(this, button);
			if (Std.isOfType(field, TouchButton))
				storedButtonsIDs.set(button, Reflect.getProperty(field, 'IDs'));
		}

		// Estilo Sonic.exe Unofficial: 4 carriles a lo alto con un hueco al centro (ahí van los botones extra)
		final splitLayout:Bool = !arrowsLayout && ClientPrefs.data.hitboxType == "Sonic (Arrows)";
		usesSafeStripLayout = !arrowsLayout && !splitLayout && extraMode != NONE;

		final offsetFir:Float = currentOffsetFir();
		final offsetSec:Float = currentOffsetSec();

		// V-Slice style arrows layout (centered, fixed size)
		if (arrowsLayout)
		{
			final SCREEN_MIDDLE = FlxG.width / 2;
			final ARROW_HITBOX_SIZE = 270;
			final ARROW_DISTANCE = 220;
			final ARROW_SPREAD = 30;

			add(buttonLeft = createHint(SCREEN_MIDDLE - (ARROW_DISTANCE * 1.5) - (ARROW_HITBOX_SIZE / 2) - ARROW_SPREAD, 0, ARROW_HITBOX_SIZE,
				FlxG.height, 0xFFC24B99, 'LEFT'));
			add(buttonDown = createHint(SCREEN_MIDDLE - (ARROW_DISTANCE * 0.5) - (ARROW_HITBOX_SIZE / 2) - ARROW_SPREAD, 0, ARROW_HITBOX_SIZE,
				FlxG.height, 0xFF00FFFF, 'DOWN'));
			add(buttonUp = createHint(SCREEN_MIDDLE + (ARROW_DISTANCE * 0.5) - (ARROW_HITBOX_SIZE / 2) + ARROW_SPREAD, 0, ARROW_HITBOX_SIZE,
				FlxG.height, 0xFF12FA05, 'UP'));
			add(buttonRight = createHint(SCREEN_MIDDLE + (ARROW_DISTANCE * 1.5) - (ARROW_HITBOX_SIZE / 2) + ARROW_SPREAD, 0, ARROW_HITBOX_SIZE,
				FlxG.height, 0xFFF9393F, 'RIGHT'));
		}
		else if (splitLayout)
		{
			final GAP:Int = 200; // ancho del hueco central (en pixeles del juego, de 1280)
			final laneW:Int = Std.int((FlxG.width - GAP) / 4);
			final gapX:Int = laneW * 2;
			final rightX:Int = gapX + GAP;
			final halfH:Int = Std.int(FlxG.height / 2);

			add(buttonLeft  = createHint(0, 0, laneW, FlxG.height, 0xFFC24B99, 'LEFT'));
			add(buttonDown  = createHint(laneW, 0, laneW, FlxG.height, 0xFF00FFFF, 'DOWN'));
			add(buttonUp    = createHint(rightX, 0, laneW, FlxG.height, 0xFF12FA05, 'UP'));
			add(buttonRight = createHint(rightX + laneW, 0, FlxG.width - (rightX + laneW), FlxG.height, 0xFFF9393F, 'RIGHT'));

			switch (extraMode)
			{
				case SINGLE:
					add(buttonExtra = createHint(gapX, 0, GAP, FlxG.height, 0xFF0066FF, 'S'));
				case DOUBLE:
					add(buttonExtra  = createHint(gapX, 0, GAP, halfH, 0xFF0066FF, 'S'));
					add(buttonExtra2 = createHint(gapX, halfH, GAP, FlxG.height - halfH, 0xA6FF00, 'G'));
				default: // sin extras: el hueco queda libre para no tocar carriles por error
			}
		}
		else
		{
			switch (extraMode)
			{
				case NONE:
					add(buttonLeft  = createHint(0, 0, Std.int(FlxG.width / 4), FlxG.height, 0xFFC24B99, 'LEFT'));
					add(buttonDown  = createHint(FlxG.width / 4, 0, Std.int(FlxG.width / 4), FlxG.height, 0xFF00FFFF, 'DOWN'));
					add(buttonUp    = createHint(FlxG.width / 2, 0, Std.int(FlxG.width / 4), FlxG.height, 0xFF12FA05, 'UP'));
					add(buttonRight = createHint((FlxG.width / 2) + (FlxG.width / 4), 0, Std.int(FlxG.width / 4), FlxG.height, 0xFFF9393F, 'RIGHT'));

				case SINGLE:
					add(buttonLeft  = createHint(0, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFFC24B99, 'LEFT'));
					add(buttonDown  = createHint(FlxG.width / 4, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFF00FFFF, 'DOWN'));
					add(buttonUp    = createHint(FlxG.width / 2, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFF12FA05, 'UP'));
					add(buttonRight = createHint((FlxG.width / 2) + (FlxG.width / 4), offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFFF9393F, 'RIGHT'));
					add(buttonExtra = createHint(0, offsetFir, FlxG.width, Std.int(FlxG.height / 4), 0xFF0066FF, 'S'));

				case DOUBLE:
					add(buttonLeft   = createHint(0, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFFC24B99, 'LEFT'));
					add(buttonDown   = createHint(FlxG.width / 4, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFF00FFFF, 'DOWN'));
					add(buttonUp     = createHint(FlxG.width / 2, offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFF12FA05, 'UP'));
					add(buttonRight  = createHint((FlxG.width / 2) + (FlxG.width / 4), offsetSec, Std.int(FlxG.width / 4), Std.int(FlxG.height / 4) * 3, 0xFFF9393F, 'RIGHT'));
					add(buttonExtra2 = createHint(Std.int(FlxG.width / 2), offsetFir, Std.int(FlxG.width / 2), Std.int(FlxG.height / 4), 0xA6FF00, 'G'));
					add(buttonExtra  = createHint(0, offsetFir, Std.int(FlxG.width / 2), Std.int(FlxG.height / 4), 0xFF0066FF, 'S'));
			}
		}

		for (button in Reflect.fields(this))
		{
			if (Std.isOfType(Reflect.field(this, button), TouchButton))
				Reflect.setProperty(Reflect.getProperty(this, button), 'IDs', storedButtonsIDs.get(button));
		}

		storedButtonsIDs.clear();
		scrollFactor.set();
		updateTrackedButtons();

		if (usesSafeStripLayout)
		{
			lastOffsetFir = currentOffsetFir();
			lastOffsetSec = currentOffsetSec();
			refreshInfinityOffset();
		}

		instance = this;
	}

	/**
	 * En el layout "Sonic (Arrows)", ajusta el botón S (y G si existe) en el hueco central
	 * para que los botones automáticos de mods queden apilados debajo de S sin solaparse.
	 */
	public function reserveCenterGapForModKeys(modKeyCount:Int):{x:Float, y:Float, width:Int, height:Int}
	{
		final GAP:Int = 200;
		final laneW:Int = Std.int((FlxG.width - GAP) / 4);
		final gapX:Int = laneW * 2;
		final hasS:Bool = (buttonExtra != null && members.contains(buttonExtra));
		final hasG:Bool = (buttonExtra2 != null && members.contains(buttonExtra2));

		if (hasS && !hasG)
		{
			var sHeight:Int = Std.int(Math.max(140, Math.min(240, FlxG.height / (modKeyCount + 1))));
			resizeSonicExtraButton(buttonExtra, gapX, 0, GAP, sHeight, 'S');
			return {x: gapX, y: sHeight, width: GAP, height: FlxG.height - sHeight};
		}
		else if (hasS && hasG)
		{
			var slotH:Int = Std.int(Math.max(100, FlxG.height / (modKeyCount + 2)));
			resizeSonicExtraButton(buttonExtra, gapX, 0, GAP, slotH, 'S');
			resizeSonicExtraButton(buttonExtra2, gapX, FlxG.height - slotH, GAP, slotH, 'G');
			return {x: gapX, y: slotH, width: GAP, height: FlxG.height - slotH * 2};
		}

		var topPad:Int = 160;
		return {x: gapX, y: topPad, width: GAP, height: FlxG.height - topPad};
	}

	function resizeSonicExtraButton(btn:TouchButton, x:Float, y:Float, width:Int, height:Int, arrowGraphic:String):Void
	{
		if (btn == null)
			return;
		btn.loadGraphic(createHintGraphic(width, height));
		btn.setPosition(x, y);
		btn.updateHitbox();
		if (btn.label != null)
		{
			btn.label.loadGraphic(Paths.image('touchpad/$arrowGraphic', "mobile"));
			var iconSize:Int = Std.int(Math.min(Math.min(width * 0.42, height * 0.55), 100));
			btn.label.setGraphicSize(iconSize, iconSize);
			btn.label.updateHitbox();
			btn.label.offset.set(0, 0);
			btn.setPosition(x, y);
		}
	}

	private var lastOffsetFir:Float = 0;
	private var lastOffsetSec:Float = 0;
	private var usesSafeStripLayout:Bool = false;

	function refreshInfinityOffset():Void
	{
		var verticalOffset:Float = MobileScaleMode.getVerticalOffset();
		var targetFir:Float = currentOffsetFir() + verticalOffset;
		var targetSec:Float = currentOffsetSec() + verticalOffset;

		if (targetFir != lastOffsetFir)
		{
			var delta = targetFir - lastOffsetFir;
			lastOffsetFir = targetFir;
			if (buttonExtra  != null) buttonExtra.y  += delta;
			if (buttonExtra2 != null) buttonExtra2.y += delta;
		}

		if (targetSec != lastOffsetSec)
		{
			var delta = targetSec - lastOffsetSec;
			lastOffsetSec = targetSec;
			if (buttonLeft  != null) buttonLeft.y  += delta;
			if (buttonDown  != null) buttonDown.y  += delta;
			if (buttonUp    != null) buttonUp.y    += delta;
			if (buttonRight != null) buttonRight.y += delta;
		}
	}

	inline function currentOffsetFir():Float
		return ClientPrefs.data.hitboxPos ? Std.int(FlxG.height / 4) * 3 : 0;

	inline function currentOffsetSec():Float
		return ClientPrefs.data.hitboxPos ? 0 : Std.int(FlxG.height / 4);

	override function update(elapsed:Float):Void
	{
		if (usesSafeStripLayout)
			refreshInfinityOffset();
		super.update(elapsed);
	}

	/**
	 * Clean up memory.
	 */
	override function destroy()
	{
		super.destroy();
		onButtonUp.destroy();
		onButtonDown.destroy();

		for (fieldName in Reflect.fields(this))
		{
			var field = Reflect.field(this, fieldName);
			if (Std.isOfType(field, TouchButton))
				Reflect.setField(this, fieldName, FlxDestroyUtil.destroy(field));
		}
	}

	static final SONIC_ARROWS:Array<String> = ['LEFT', 'DOWN', 'UP', 'RIGHT'];

	private function createHint(X:Float, Y:Float, Width:Int, Height:Int, Color:Int = 0xFFFFFF, ?ArrowGraphic:String = null):TouchButton
	{
		var isSonicArrows:Bool = (ClientPrefs.data.hitboxType == "Sonic (Arrows)");
		// En Sonic la barra se ve siempre (tenue) y se ilumina al tocar; en los demás estilos se oculta
		var idleHintAlpha:Float = isSonicArrows ? ClientPrefs.data.controlsAlpha * 0.45 : 0.00001;
		var hint = new TouchButton(X, Y);
		hint.statusAlphas = [];
		hint.statusIndicatorType = NONE;
		hint.loadGraphic(createHintGraphic(Width, Height));

		var labelSpr = new FlxSprite();
		hint.labelStatusDiff = (ClientPrefs.data.hitboxType != "Hidden") ? ClientPrefs.data.controlsAlpha : 0.00001;
		if (isSonicArrows && ArrowGraphic != null)
		{
			// Flechas propias del estilo Sonic en touchpad/sonic/; S y G siguen usando las del touchpad
			var arrowPath:String = SONIC_ARROWS.contains(ArrowGraphic) ? 'touchpad/sonic/$ArrowGraphic' : 'touchpad/$ArrowGraphic';
			labelSpr.loadGraphic(Paths.image(arrowPath, "mobile"));
			var iconSize:Int = Std.int(Math.min(Math.min(Width * 0.42, Height * 0.30), 116));
			labelSpr.setGraphicSize(iconSize, iconSize);
			labelSpr.updateHitbox();
			hint.label = labelSpr;
			var edgePad:Float = 28;
			var verticalShift:Float = Math.max(0, (hint.height - hint.label.height) / 2 - edgePad);
			if (ClientPrefs.data.hitboxPos)
				hint.label.offset.y -= verticalShift;
			else
				hint.label.offset.y += verticalShift;
		}
		else
		{
			labelSpr.loadGraphic(createHintGraphic(Width, Math.floor(Height * 0.035), true));
			hint.label = labelSpr;
			if (ClientPrefs.data.hitboxPos)
				hint.label.offset.y -= (hint.height - hint.label.height) / 2;
			else
				hint.label.offset.y += (hint.height - hint.label.height) / 2;
		}

		if (ClientPrefs.data.hitboxType != "Hidden")
		{
			var hintTween:FlxTween = null;
			var hintLaneTween:FlxTween = null;

			hint.onDown.callback = function()
			{
				onButtonDown.dispatch(hint);

				if (hintTween != null)
					hintTween.cancel();

				if (hintLaneTween != null)
					hintLaneTween.cancel();

				hintTween = FlxTween.tween(hint, {alpha: ClientPrefs.data.controlsAlpha}, ClientPrefs.data.controlsAlpha / 100, {
					ease: FlxEase.circInOut,
					onComplete: (twn:FlxTween) -> hintTween = null
				});

				if (isSonicArrows)
				{
					hintLaneTween = FlxTween.tween(hint.label, {alpha: Math.min(1.0, ClientPrefs.data.controlsAlpha + 0.35)}, 0.03, {
						ease: FlxEase.circOut,
						onComplete: (twn:FlxTween) -> hintLaneTween = null
					});
				}
				else
				{
					hintLaneTween = FlxTween.tween(hint.label, {alpha: 0.00001}, ClientPrefs.data.controlsAlpha / 10, {
						ease: FlxEase.circInOut,
						onComplete: (twn:FlxTween) -> hintLaneTween = null
					});
				}
			}

			hint.onOut.callback = hint.onUp.callback = function()
			{
				onButtonUp.dispatch(hint);

				if (hintTween != null)
					hintTween.cancel();

				if (hintLaneTween != null)
					hintLaneTween.cancel();

				hintTween = FlxTween.tween(hint, {alpha: idleHintAlpha}, ClientPrefs.data.controlsAlpha / 10, {
					ease: FlxEase.circInOut,
					onComplete: (twn:FlxTween) -> hintTween = null
				});

				hintLaneTween = FlxTween.tween(hint.label, {alpha: ClientPrefs.data.controlsAlpha}, ClientPrefs.data.controlsAlpha / 100, {
					ease: FlxEase.circInOut,
					onComplete: (twn:FlxTween) -> hintLaneTween = null
				});
			}
		}
		else
		{
			hint.onDown.callback = () -> onButtonDown.dispatch(hint);
			hint.onOut.callback = hint.onUp.callback = () -> onButtonUp.dispatch(hint);
		}

		hint.immovable = hint.multiTouch = true;
		hint.solid = hint.moves = false;
		hint.alpha = (ClientPrefs.data.hitboxType != "Hidden") ? idleHintAlpha : 0.00001;
		hint.label.alpha = (ClientPrefs.data.hitboxType != "Hidden") ? ClientPrefs.data.controlsAlpha : 0.00001;
		hint.canChangeLabelAlpha = false;
		hint.label.antialiasing = hint.antialiasing = ClientPrefs.data.antialiasing;
		hint.color = Color;
		// En Sonic los íconos van en blanco: teñidos del color del carril se perderían sobre la barra
		if (isSonicArrows && ArrowGraphic != null)
			hint.label.color = FlxColor.WHITE;
		#if FLX_DEBUG
		hint.ignoreDrawDebug = true;
		#end
		return hint;
	}

	function createHintGraphic(Width:Int, Height:Int, ?isLane:Bool = false):FlxGraphic
	{
		var shape:Shape = new Shape();
		shape.graphics.beginFill(0xFFFFFF);

		if (ClientPrefs.data.hitboxType == "No Gradient")
		{
			var matrix:Matrix = new Matrix();
			matrix.createGradientBox(Width, Height, 0, 0, 0);

			if (isLane)
				shape.graphics.beginFill(0xFFFFFF);
			else
				shape.graphics.beginGradientFill(RADIAL, [0xFFFFFF, 0xFFFFFF], [0, 1], [60, 255], matrix, PAD, RGB, 0);
			shape.graphics.drawRect(0, 0, Width, Height);
			shape.graphics.endFill();
		}
		else if (ClientPrefs.data.hitboxType == "No Gradient (Old)")
		{
			shape.graphics.lineStyle(10, 0xFFFFFF, 1);
			shape.graphics.drawRect(0, 0, Width, Height);
			shape.graphics.endFill();
		}
		else if (ClientPrefs.data.hitboxType == "Sonic (Arrows)")
		{
			// Estilo "barra abajo": carril casi invisible y una barra de color donde va la flecha
			// (abajo si hitboxPos está activo, igual que la flecha en createHint: offset.y negativo la baja)
			var iconSize:Float = Math.min(Math.min(Width * 0.42, Height * 0.30), 116);
			var barH:Int = Std.int(Math.min(Height, iconSize + 56));
			var barAtBottom:Bool = ClientPrefs.data.hitboxPos;
			var barY:Int = barAtBottom ? Height - barH : 0;
			shape.graphics.beginFill(0xFFFFFF, 0.10);
			shape.graphics.drawRect(0, 0, Width, Height);
			shape.graphics.endFill();
			shape.graphics.beginFill(0xFFFFFF, 0.75);
			shape.graphics.drawRect(2, barY, Width - 4, barH);
			shape.graphics.endFill();
			shape.graphics.beginFill(0xFFFFFF, 1);
			// línea blanca en el borde que mira hacia el carril
			shape.graphics.drawRect(2, barAtBottom ? barY : barY + barH - 4, Width - 4, 4);
			shape.graphics.endFill();
		}
		else // if (ClientPrefs.data.hitboxType == 'Gradient')
		{
			shape.graphics.lineStyle(3, 0xFFFFFF, 1);
			shape.graphics.drawRect(0, 0, Width, Height);
			shape.graphics.lineStyle(0, 0, 0);
			shape.graphics.drawRect(3, 3, Width - 6, Height - 6);
			shape.graphics.endFill();
			if (isLane)
				shape.graphics.beginFill(0xFFFFFF);
			else
				shape.graphics.beginGradientFill(RADIAL, [0xFFFFFF, FlxColor.TRANSPARENT], [1, 0], [0, 255], null, null, null, 0.5);
			shape.graphics.drawRect(3, 3, Width - 6, Height - 6);
			shape.graphics.endFill();
		}

		var bitmap:BitmapData = new BitmapData(Width, Height, true, 0);
		bitmap.draw(shape);

		return FlxG.bitmap.add(bitmap);
	}
}
