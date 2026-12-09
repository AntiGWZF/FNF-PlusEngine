package backend;

import haxe.Timer;
import sys.thread.FixedThreadPool;
import sys.thread.Mutex;

/** Tracks queued AND running tasks; shutting down a pool alone does not join it. */
class LoadTaskGroup
{
	final pool:Null<FixedThreadPool>;
	final mainThread:Bool;
	final queue:Array<Void->Void> = [];
	final lock:Mutex = new Mutex();
	var pending:Int = 0;
	var cancelled:Bool = false;
	var closed:Bool = false;

	public function new(threads:Int)
	{
		mainThread = #if android true #else (threads <= 0) #end;
		pool = mainThread ? null : new FixedThreadPool(threads);
	}

	public function isIdle():Bool
	{
		lock.acquire();
		var idle = pending == 0;
		lock.release();
		return idle;
	}

	public function isCancelled():Bool
	{
		lock.acquire();
		var result = cancelled;
		lock.release();
		return result;
	}

	public function run(task:Void->Void):Bool
	{
		lock.acquire();
		if (closed)
		{
			lock.release();
			return false;
		}
		pending++;
		if (mainThread)
		{
			queue.push(task);
			lock.release();
			return true;
		}
		try
		{
			pool.run(() ->
			{
				try
				{
					if (!isCancelled())
						task();
				}
				catch (error:Dynamic)
				{
					trace('Loading task failed: $error');
				}
				// Last shared-state operation: idle means task bodies can no longer publish.
				lock.acquire();
				pending--;
				lock.release();
			});
		}
		catch (error:Dynamic)
		{
			pending--;
			lock.release();
			throw error;
		}
		lock.release();
		return true;
	}

	/** Executes queued main-thread tasks up to budgetMs (~8 ms) without blocking the UI. */
	public function pump(budgetMs:Float = 8.0):Int
	{
		if (!mainThread)
			return 0;

		final budgetSec:Float = budgetMs > 0 ? budgetMs / 1000.0 : 0.0;
		final startTime:Float = Timer.stamp();
		var executed:Int = 0;

		while (true)
		{
			lock.acquire();
			if (cancelled)
			{
				pending -= queue.length;
				queue.resize(0);
				lock.release();
				break;
			}
			if (queue.length == 0)
			{
				lock.release();
				break;
			}
			var task:Void->Void = queue.shift();
			lock.release();

			try
			{
				if (!isCancelled())
					task();
			}
			catch (error:Dynamic)
			{
				trace('Loading task failed: $error');
			}

			lock.acquire();
			pending--;
			lock.release();

			executed++;
			if (budgetSec > 0 && (Timer.stamp() - startTime) >= budgetSec)
				break;
		}

		return executed;
	}

	/** Running native work finishes cooperatively; queued task bodies are skipped. */
	public function cancel():Void
	{
		lock.acquire();
		cancelled = true;
		closeLocked();
		if (mainThread)
		{
			pending -= queue.length;
			queue.resize(0);
		}
		lock.release();
	}

	public function shutdown():Void
	{
		lock.acquire();
		closeLocked();
		lock.release();
	}

	function closeLocked():Void
	{
		if (!closed)
		{
			closed = true;
			if (pool != null)
				pool.shutdown();
		}
	}
}
