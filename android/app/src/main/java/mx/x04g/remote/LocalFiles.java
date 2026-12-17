package mx.x04g.remote;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import io.flutter.plugin.common.MethodChannel;
import java.io.*;
import java.util.concurrent.Executor;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Use only Android's local-only document picker. No broad storage access. */
final class LocalFiles {
    private static final int OPEN=4521,SAVE=4522,MAX=12*1024*1024;
    private final Activity host;
    private final Executor executor;
    private MethodChannel.Result pending;
    private String output;

    LocalFiles(Activity host,Executor executor){this.host=host;this.executor=executor;}
    boolean busy(){return pending!=null;}
    void request(MethodChannel.Result result,String body,boolean backup){
        if(busy()){result.error("busy","Termina la selección anterior.",null);return;}
        boolean writing=body!=null;
        if(writing&&(!body.startsWith("XREMOTE1.")||body.length()>MAX)){
            result.error("size","La copia excede el límite de 12 MB.",null);return;
        }
        Intent i=new Intent(writing?Intent.ACTION_CREATE_DOCUMENT:Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_LOCAL_ONLY,true)
            .setType(writing?"application/octet-stream":"*/*");
        if(writing)i.putExtra(Intent.EXTRA_TITLE,backup?"Biblioteca.xbackup":"Control.xremote");
        pending=result;output=body;
        try{host.startActivityForResult(i,writing?SAVE:OPEN);}
        catch(Exception e){pending=null;output=null;result.error("picker","No se pudo abrir el selector de archivos.",null);}
    }
    boolean handle(int request,int code,Intent data){
        if(request!=OPEN&&request!=SAVE)return false;
        MethodChannel.Result r=pending;String body=output;
        output=null;pending=null;
        if(r==null)return true;
        Uri uri=data!=null?data.getData():null;
        if(code!=Activity.RESULT_OK||uri==null){r.success(null);return true;}
        if(!"content".equals(uri.getScheme())){r.error("uri","Selecciona un archivo local.",null);return true;}
        executor.execute(()->{
            try{
                if(request==SAVE){
                    try(OutputStream out=host.getContentResolver().openOutputStream(uri,"wt")){
                        out.write(body.getBytes(UTF_8));
                    }
                    host.runOnUiThread(()->r.success(true));
                }else{
                    try(InputStream in=host.getContentResolver().openInputStream(uri);
                        ByteArrayOutputStream bytes=new ByteArrayOutputStream()){
                        byte[] buffer=new byte[8192];
                        int n;
                        while((n=in.read(buffer))!=-1){
                            if(bytes.size()+n>MAX)throw new IOException();
                            bytes.write(buffer,0,n);
                        }
                        String text=new String(bytes.toByteArray(),UTF_8).trim();
                        host.runOnUiThread(()->r.success(text));
                    }
                }
            }catch(Exception e){host.runOnUiThread(()->r.error("file","No se pudo leer o guardar el archivo local (máximo 12 MB).",null));}
        });
        return true;
    }
}
