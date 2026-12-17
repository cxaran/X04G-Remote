package mx.x04g.remote;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.net.Uri;
import android.os.*;
import android.widget.RemoteViews;
import android.widget.Toast;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.IOException;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;

/** Each instance stores just a button reference and its appearance. No radio codes or credentials. */
public final class RemoteWidget extends AppWidgetProvider {
    private static final String FIRE="mx.x04g.remote.TAP", PIN="mx.x04g.remote.PIN";
    private static final String PREFIX="button.";
    static final String EDIT="mx.x04g.remote.EDIT";
    private static final AtomicBoolean BUSY=new AtomicBoolean();
    private static volatile long blockedUntil;
    private static final Handler MAIN=new Handler(Looper.getMainLooper());

    static void configure(Activity host,String buttonId) {
        host.startActivity(new Intent(host,WidgetEditor.class).setAction(EDIT).putExtra("id",buttonId));
    }

    private static SharedPreferences prefs(Context c){return c.getSharedPreferences("remote.widgets",0);}
    private static String key(int id){return PREFIX+id;}
    static JSONObject style(Context c,int id){
        try{return new JSONObject(prefs(c).getString(key(id),"{}"));}
        catch(Exception ignored){return new JSONObject();}
    }
    static boolean owns(Context c,int id) {
        if(id<=0)return false;
        AppWidgetProviderInfo info=AppWidgetManager.getInstance(c).getAppWidgetInfo(id);
        return info!=null && new ComponentName(c,RemoteWidget.class).equals(info.provider);
    }
    static int[] ids(Context c){
        return AppWidgetManager.getInstance(c).getAppWidgetIds(new ComponentName(c,RemoteWidget.class));
    }
    static JSONArray controls(Context c)throws Exception{
        String library=WidgetBridge.library(c);
        return new JSONArray(library==null||library.isEmpty()?"[]":library);
    }
    private static JSONObject find(Context c,String target)throws Exception{
        JSONArray controls=controls(c);
        for(int r=0;r<controls.length();r++){
            JSONArray buttons=controls.getJSONObject(r).getJSONArray("buttons");
            for(int i=0;i<buttons.length();i++){
                JSONObject b=buttons.getJSONObject(i);
                if(target==null?b.optBoolean("fav"):target.equals(b.optString("id")))return b;
            }
        }
        return null;
    }

    static void save(Context c,int id,JSONObject value){
        if(!owns(c,id))return;
        prefs(c).edit().putString(key(id),value.toString()).remove("old."+id).apply();
        draw(c,id,false);
    }
    // Version 0.2 had a single favorite shared across all already installed widgets.
    private static void upgrade(Context c,int id){
        if(!prefs(c).getBoolean("old."+id,false)||prefs(c).contains(key(id)))return;
        try{
            JSONObject b=find(c,null);
            if(b==null||b.optString("id").isEmpty())return;
            JSONObject cfg=new JSONObject().put("id",b.getString("id"))
                .put("token",UUID.randomUUID().toString()).put("icon",b.optBoolean("rf")?0:1)
                .put("description",b.optString("name","Control"));
            prefs(c).edit().putString(key(id),cfg.toString()).remove("old."+id).apply();
        }catch(Exception ignored){}
    }
    static void refresh(Context c){
        for(int id:ids(c)){
            upgrade(c,id);
            draw(c,id,false);
        }
    }

    private static RemoteViews view(Context c,JSONObject value,boolean busy){
        RemoteViews v=new RemoteViews(c.getPackageName(),R.layout.quick);
        v.setImageViewBitmap(R.id.tile,WidgetArt.image(value,busy));
        v.setContentDescription(R.id.tile,value.optString("description","Configurar botón"));
        return v;
    }
    private static void draw(Context c,int id,boolean busy){
        JSONObject value=style(c,id);
        boolean configured=!value.optString("id").isEmpty();
        if(!configured)try{value.put("icon",9);}catch(Exception ignored){}
        RemoteViews v=view(c,value,busy);
        int flags=PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT;
        PendingIntent tap;
        if(configured){
            Intent fire=new Intent(c,RemoteWidget.class).setAction(FIRE)
                .setData(Uri.parse("x04g-widget://tap/"+id+"/"+value.optString("token")))
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id);
            tap=PendingIntent.getBroadcast(c,id,fire,flags);
        }else{
            Intent editor=new Intent(c,WidgetEditor.class).setAction(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id);
            tap=PendingIntent.getActivity(c,id,editor,flags);
        }
        v.setOnClickPendingIntent(R.id.tile,tap);
        AppWidgetManager.getInstance(c).updateAppWidget(id,v);
    }

    static boolean requestPin(Context c,JSONObject value){
        AppWidgetManager m=AppWidgetManager.getInstance(c);
        if(!m.isRequestPinAppWidgetSupported())return false;
        String token=value.optString("token");
        Intent pinned=new Intent(c,RemoteWidget.class).setAction(PIN)
            .setData(Uri.parse("x04g-widget://created/"+token)).putExtra("style",value.toString());
        // The launcher fills EXTRA_APPWIDGET_ID; the explicit callback is consumed once.
        int flags=PendingIntent.FLAG_ONE_SHOT;
        if(Build.VERSION.SDK_INT>=31)flags|=PendingIntent.FLAG_MUTABLE;
        PendingIntent done=PendingIntent.getBroadcast(c,0,pinned,flags);
        Bundle preview=new Bundle();
        preview.putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW,view(c,value,false));
        return m.requestPinAppWidget(new ComponentName(c,RemoteWidget.class),preview,done);
    }

    private static void toast(Context c,String msg){
        MAIN.post(()->Toast.makeText(c,msg,Toast.LENGTH_SHORT).show());
    }
    private void tap(Context c,int id,JSONObject cfg){
        KeyguardManager guard=(KeyguardManager)c.getSystemService(Context.KEYGUARD_SERVICE);
        if(guard!=null && guard.isDeviceLocked()){toast(c,"Desbloquea el teléfono.");return;}
        if(SystemClock.elapsedRealtime()<blockedUntil||!BUSY.compareAndSet(false,true))return;
        PendingResult result=goAsync();
        try{draw(c,id,true);}catch(RuntimeException ignored){}
        new Thread(()->{
            try{
                JSONObject b=find(c,cfg.getString("id"));
                if(b==null){
                    prefs(c).edit().remove(key(id)).apply();
                    toast(c,"Se eliminó el botón. Toca + para elegir otro.");
                    return;
                }
                boolean phone=cfg.optBoolean("phone")&&!b.getBoolean("rf");

                if(!owns(c,id)||!cfg.optString("token").equals(style(c,id).optString("token")))return;
                String response=WidgetBridge.send(c,b,phone);
                toast(c,response);
            }catch(Exception e){
                String msg=e instanceof IOException?e.getMessage():null;
                toast(c,msg==null||msg.isEmpty()?"Revisa el dispositivo en X04G Remote.":msg);
            }finally{
                blockedUntil=SystemClock.elapsedRealtime()+1500;
                BUSY.set(false);
                try{if(owns(c,id))draw(c,id,false);}
                catch(RuntimeException ignored){}
                finally{result.finish();}
            }
        },"X04G-widget").start();
    }

    @Override public void onReceive(Context c,Intent intent){
        String action=intent.getAction();
        int id=intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,0);
        if(Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)){
            if(!prefs(c).getBoolean("installed",false)){
                SharedPreferences.Editor e=prefs(c).edit().putBoolean("installed",true);
                for(int old:ids(c))if(!prefs(c).contains(key(old)))e.putBoolean("old."+old,true);
                e.apply();
            }
            refresh(c);return;
        }
        if(PIN.equals(action)||FIRE.equals(action)){
            if(!owns(c,id)||intent.getData()==null)return;
            String token=intent.getData().getLastPathSegment();
            if(token==null||token.length()!=36)return;
            if(PIN.equals(action)){
                try{
                    JSONObject value=new JSONObject(intent.getStringExtra("style"));
                    if(token.equals(value.optString("token"))&&!prefs(c).contains(key(id)))save(c,id,value);
                }catch(Exception ignored){}
            }else{
                JSONObject cfg=style(c,id);
                if(token.equals(cfg.optString("token")))tap(c.getApplicationContext(),id,cfg);
            }
            return;
        }
        super.onReceive(c,intent);
    }
    @Override public void onUpdate(Context c,AppWidgetManager m,int[] ids){
        for(int id:ids){upgrade(c,id);draw(c,id,false);}
    }
    @Override public void onDeleted(Context c,int[] ids){
        SharedPreferences.Editor e=prefs(c).edit();
        for(int id:ids)e.remove(key(id)).remove("old."+id);
        e.apply();
    }
}

