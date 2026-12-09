package mobile.backend;

#if android
import android.Tools;
import android.widget.Toast;
import lime.system.JNI;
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
}
