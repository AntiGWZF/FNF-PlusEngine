package macros;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;

class PlusFlxMacro
{
	public static macro function buildFlxBasic():Array<Field>
	{
		var fields:Array<Field> = Context.getBuildFields();
		if (!hasField(fields, "zIndex"))
		{
			fields.push({
				name: "zIndex",
				access: [APublic],
				kind: FVar(macro :Int, macro $v{0}),
				pos: Context.currentPos()
			});
		}
		return fields;
	}

	public static macro function buildFlxSprite():Array<Field>
	{
		var fields:Array<Field> = Context.getBuildFields();
		if (!hasField(fields, "getCamerasLegacy") && !hasFieldInSuper("getCamerasLegacy"))
		{
			fields.push({
				name: "getCamerasLegacy",
				access: [APublic],
				kind: FFun({
					args: [],
					ret: macro :Array<flixel.FlxCamera>,
					expr: macro return cameras
				}),
				pos: Context.currentPos()
			});
		}
		return fields;
	}

	public static macro function buildFlxPath():Array<Field>
	{
		var fields:Array<Field> = Context.getBuildFields();
		if (!hasField(fields, "drawDebugOnCamera") && !hasFieldInSuper("drawDebugOnCamera"))
		{
			var body:Expr = if (Context.defined("FLX_DEBUG")) macro drawDebug(camera) else macro {};
			fields.push({
				name: "drawDebugOnCamera",
				access: [APublic],
				kind: FFun({
					args: [{name: "camera", type: macro :flixel.FlxCamera}],
					ret: macro :Void,
					expr: body
				}),
				pos: Context.currentPos()
			});
		}
		return fields;
	}

	static function hasField(fields:Array<Field>, name:String):Bool
	{
		for (field in fields)
			if (field.name == name)
				return true;
		return false;
	}

	static function hasFieldInSuper(name:String):Bool
	{
		var cls = Context.getLocalClass();
		if (cls == null)
			return false;
		var sup = cls.get().superClass;
		while (sup != null)
		{
			var supType = sup.t.get();
			for (f in supType.fields.get())
				if (f.name == name)
					return true;
			sup = supType.superClass;
		}
		return false;
	}
}
#end
