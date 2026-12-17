package mx.x04g.remote;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.os.Handler;
import android.os.Looper;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** The bundled catalog is read-only. Never store the user's devices here. */
final class CatalogStore {
    private final Context context;
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final ExecutorService queue=Executors.newSingleThreadExecutor();
    private final MethodChannel channel;
    private SQLiteDatabase db;
    private volatile boolean closed;
    private static final String ASSETS="flutter_assets/catalog/";

    CatalogStore(Context ctx,FlutterEngine engine){
        context=ctx.getApplicationContext();
        channel=new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"mx.x04g/catalog");
        channel.setMethodCallHandler((call,result)->queue.execute(()->{
            try{
                Object answer=run(call);
                ui.post(()->{if(!closed)result.success(answer);});
            }catch(Exception e){
                ui.post(()->{if(!closed)result.error("catalog","No se pudo leer el catálogo local.",null);});
            }
        }));
    }

    void close(){
        closed=true;
        channel.setMethodCallHandler(null);
        queue.execute(()->{if(db!=null)db.close();});
        queue.shutdown();
    }

    private File install() throws Exception{
        File directory=context.getNoBackupFilesDir();
        byte[] hash=new byte[64];
        try(java.io.DataInputStream s=new java.io.DataInputStream(context.getAssets().open(ASSETS+"digest"))){
            s.readFully(hash);
        }
        String digest=new String(hash,StandardCharsets.US_ASCII);
        if(!digest.matches("[0-9a-f]{64}"))throw new IOException();
        File target=new File(directory,"catalog-"+digest+".sqlite");
        if(target.isFile())return target;
        File partial=File.createTempFile("catalog-", ".part",directory);
        try{
            MessageDigest sha=MessageDigest.getInstance("SHA-256");
            try(InputStream input=context.getAssets().open(ASSETS+"remotes.db");
                FileOutputStream out=new FileOutputStream(partial)){
                byte[] buf=new byte[65536];
                for(int len;(len=input.read(buf))!=-1;){
                    out.write(buf,0,len);
                    sha.update(buf,0,len);
                }
                out.getFD().sync();
            }
            String actual=String.format(Locale.ROOT,"%064x",new java.math.BigInteger(1,sha.digest()));
            if(!actual.equals(digest)||(!partial.renameTo(target)&&!target.isFile()))throw new IOException();
        }finally{if(partial.exists())partial.delete();}
        File[] older=directory.listFiles(f->f.getName().matches("catalog-[a-f0-9]{64}\\.sqlite")&&!f.equals(target));
        if(older!=null)for(File old:older)old.delete();
        return target;
    }

    private Object run(MethodCall call)throws Exception{
        if(db==null){
            File file=install();
            try{
                db=SQLiteDatabase.openDatabase(file.getPath(),null,
                    SQLiteDatabase.OPEN_READONLY|SQLiteDatabase.NO_LOCALIZED_COLLATORS);
                if(db.getVersion()!=1)throw new IOException();
            }catch(Exception error){
                if(db!=null)db.close();
                db=null;
                file.delete();
                throw error;
            }
        }
        switch(call.method){
            case "index":{
                List<Object> rows=new ArrayList<>();
                try(Cursor c=db.rawQuery("SELECT id, kind, brand, model, category, origin, qty FROM profile ORDER BY id",null)){
                    while(c.moveToNext())rows.add(Arrays.asList(c.getInt(0),c.getString(1),c.getString(2),c.getString(3),c.getString(4),c.getString(5),c.getInt(6)));
                }
                return rows;
            }
            case "keys":{
                Integer id=call.argument("id");
                try(Cursor c=db.rawQuery("SELECT labels FROM keys WHERE id=?",new String[]{String.valueOf(id)})){
                    if(c.moveToFirst())return c.getString(0);
                }
                throw new IOException();
            }
            case "blocks":{
                Integer id=call.argument("id");
                List<Integer> parts=call.argument("parts");
                if(parts==null||parts.size()>100)throw new IOException();
                Map<Integer,byte[]> data=new HashMap<>();
                for(Integer part:parts){
                    try(Cursor c=db.rawQuery("SELECT content FROM block WHERE id=? AND part=?",new String[]{String.valueOf(id),String.valueOf(part)})){
                        if(!c.moveToFirst())throw new IOException();
                        data.put(part,c.getBlob(0));
                    }
                }
                return data;
            }
            default: throw new IOException();
        }
    }
}

