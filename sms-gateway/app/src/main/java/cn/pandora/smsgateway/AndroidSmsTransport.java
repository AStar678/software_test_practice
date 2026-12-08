package cn.pandora.smsgateway;
import android.app.Activity;
import android.app.PendingIntent;
import android.content.*;
import android.os.Build;
import android.telephony.SmsManager;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

/** Wait for Android's per-part sent callbacks rather than assuming a void API call succeeded. */
public final class AndroidSmsTransport implements SmsTransport {
    private final Context context;
    public AndroidSmsTransport(Context context) { this.context=context.getApplicationContext(); }
    public Result send(String phone,String content) {
        if(phone==null || !phone.matches("\\+?[0-9]{7,15}")) return Result.fail(-2,"号码无效");
        if(content==null || content.isBlank() || content.length()>500) return Result.fail(-2,"内容无效");
        String action=context.getPackageName()+".SENT."+UUID.randomUUID();
        AtomicInteger failure=new AtomicInteger(Activity.RESULT_OK);
        final CountDownLatch[] latch=new CountDownLatch[1];
        BroadcastReceiver receiver=new BroadcastReceiver() {
            public void onReceive(Context c,Intent i) {
                if(getResultCode()!=Activity.RESULT_OK) failure.set(getResultCode());
                latch[0].countDown();
            }
        };
        boolean registered=false;
        try {
            int sub=new GatewayConfig(context).subscriptionId();
            SmsManager manager=sub>=0?SmsManager.getSmsManagerForSubscriptionId(sub):SmsManager.getDefault();
            ArrayList<String> parts=manager.divideMessage(content);
            latch[0]=new CountDownLatch(parts.size());
            if(Build.VERSION.SDK_INT>=33) context.registerReceiver(receiver,new IntentFilter(action),Context.RECEIVER_NOT_EXPORTED);
            else context.registerReceiver(receiver,new IntentFilter(action));
            registered=true;
            ArrayList<PendingIntent> callbacks=new ArrayList<>();
            for(int i=0;i<parts.size();i++) callbacks.add(PendingIntent.getBroadcast(context,i,new Intent(action).setPackage(context.getPackageName()),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_ONE_SHOT));
            manager.sendMultipartTextMessage(phone,null,parts,callbacks,null);
            if(!latch[0].await(45,TimeUnit.SECONDS)) return Result.fail(-100,"发送结果未知，请人工核查，避免重复发送");
            if(failure.get()!=Activity.RESULT_OK) return Result.fail(failure.get(),"Android 短信发送失败，代码 "+failure.get());
            return Result.ok(0,"运营商已接受（"+parts.size()+"条），不代表收件人已阅读");
        }catch(SecurityException e) {return Result.fail(-3,"缺少短信权限");}
        catch(Exception e) {return Result.fail(-4,e.getClass().getSimpleName());}
        finally {if(registered) context.unregisterReceiver(receiver);}
    }
}
