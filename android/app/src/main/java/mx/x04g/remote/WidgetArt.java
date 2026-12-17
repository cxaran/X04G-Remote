package mx.x04g.remote;

import android.graphics.*;
import org.json.JSONObject;

/** The same artwork is drawn in the editor and in the home-screen RemoteViews. */
final class WidgetArt {
    static final String[] ICONS={"Portón","Encendido","Luz","Televisión","Aire","Candado","Sonido","Favorito","Control","Más","Menos","Reproducir"};
    static final int DARK=0xff122d30, MINT=0xff9cf4cc;
    static final int[] COLORS={DARK,MINT,0xffffffff,0xff101215,0xff177b62,0xff335da9,0xff7159b7,0xffb73750,0xfff7bc56};

    static Bitmap image(JSONObject style, boolean active) {
        int bg=style.optInt("bg",DARK), ink=style.optInt("ink",MINT);
        int shape=style.optInt("shape",0);
        String name=style.optString("label","").trim();
        Bitmap b=Bitmap.createBitmap(192,192,Bitmap.Config.ARGB_8888);
        Canvas canvas=new Canvas(b);
        canvas.scale(3,3);
        Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(bg);
        if(shape==0)canvas.drawCircle(32,32,31,p);
        else if(shape==1)canvas.drawRoundRect(1,1,63,63,16,16,p);
        p.setColor(ink);
        if(!name.isEmpty()){
            p.setTypeface(Typeface.create("sans-serif-medium",Typeface.NORMAL));
            p.setTextSize(9);
            p.setTextAlign(Paint.Align.CENTER);
            if(p.measureText(name)>42)p.setTextSize(9*42/p.measureText(name));
            canvas.drawText(name,32,51,p);
        }
        canvas.save();
        canvas.translate(32,name.isEmpty()?32:26);
        float scale=style.optInt("scale",100)/100f*(name.isEmpty()?1f:0.79f);
        canvas.scale(scale,scale);
        canvas.translate(-32,-32);
        icon(canvas,p,style.optInt("icon",0));
        canvas.restore();
        if(active){
            p.setStyle(Paint.Style.FILL);
            p.setColor(0xfff9b748);
            canvas.drawCircle(54,10,5,p);
        }
        return b;
    }

    private static void poly(Canvas c,Paint p,float... a){
        Path path=new Path();
        path.moveTo(a[0],a[1]);
        for(int i=2;i<a.length;i+=2)path.lineTo(a[i],a[i+1]);
        c.drawPath(path,p);
    }

    private static void icon(Canvas c,Paint p,int icon){
        p.setStyle(Paint.Style.STROKE);
        p.setStrokeWidth(2.9f);
        p.setStrokeCap(Paint.Cap.ROUND);
        p.setStrokeJoin(Paint.Join.ROUND);
        switch(icon){
            case 1:
                c.drawArc(17,18,47,48,-57,294,false,p);
                poly(c,p,32,15,32,32);break;
            case 2:
                c.drawArc(20,15,44,39,36,-252,false,p);
                poly(c,p,22.3f,34,26,41,38,41,41.7f,34);
                poly(c,p,28,46,36,46);
                poly(c,p,30,50,34,50);break;
            case 3:
                c.drawRoundRect(14,19,50,41,3,3,p);
                poly(c,p,24,47,40,47);
                poly(c,p,32,41,32,47);break;
            case 4:
                for(int i=0;i<6;i++){
                    poly(c,p,32,15,32,32);
                    poly(c,p,27,19,32,24,37,19);c.rotate(60,32,32);
                }break;
            case 5:
                c.drawRoundRect(19,28,45,47,4,4,p);
                c.drawArc(24,14,40,30,180,180,false,p);
                poly(c,p,24,22,24,28);poly(c,p,40,22,40,28);poly(c,p,32,36,32,39);break;
            case 6:
                poly(c,p,16,27,23,27,32,19,32,45,23,37,16,37,16,27);
                c.drawArc(28,23,42,41,-54,108,false,p);
                c.drawArc(23,16,49,48,-54,108,false,p);break;
            case 7:
                poly(c,p,32,15,37,26,49,27,40,36,43,48,32,42,21,48,24,36,15,27,27,26,32,15);break;
            case 8:
                c.drawArc(10,18,54,54,218,104,false,p);
                c.drawArc(18,26,46,50,220,100,false,p);
                c.drawRoundRect(26,34,38,49,3,3,p);
                poly(c,p,32,39,32,40);break;
            case 9:poly(c,p,32,18,32,46);poly(c,p,18,32,46,32);break;
            case 10:poly(c,p,18,32,46,32);break;
            case 11:poly(c,p,23,17,46,32,23,47,23,17);break;
            default:
                poly(c,p,15,27,32,18,49,27);
                poly(c,p,19,26,19,46);poly(c,p,45,26,45,46);
                poly(c,p,24,45,24,29,40,29,40,45);
                poly(c,p,24,34,40,34);poly(c,p,24,39,40,39);
        }
    }
}
