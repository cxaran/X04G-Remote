package mx.x04g.remote;

import android.app.*;
import android.appwidget.AppWidgetManager;
import android.content.Intent;
import android.content.DialogInterface;
import android.content.res.ColorStateList;
import android.graphics.*;
import android.graphics.drawable.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import org.json.*;
import java.util.*;

import static android.view.ViewGroup.LayoutParams.MATCH_PARENT;
import static android.view.ViewGroup.LayoutParams.WRAP_CONTENT;

/** Editor for both launcher configuration and in-app pinning. It never sends a command. */
public final class WidgetEditor extends Activity {
    private static final int GREEN=0xff006b62, MINT=0xff90f0d1, DARK=0xff172832;
    private static final int BG=0xfff2f5f6, MUTED=0xff4b606b, LINE=0xffd8e2e4;
    private static final String[] COLOR_NAMES={"Petróleo","Menta","Blanco","Negro","Verde","Azul","Violeta","Rojo","Amarillo"};
    private final List<JSONObject> controls=new ArrayList<>();
    private final List<ImageView> icons=new ArrayList<>();
    private int widget,rc,bc;
    private boolean phoneAvailable,adding,editing,customIcon,stackFields;
    private JSONObject style;
    private Typeface regular,strong;
    private ImageView preview;
    private LinearLayout page,hero;
    private TextView device,button,sender,action,protocol,warning,background,foreground;

    private int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private GradientDrawable bg(int color,int radius){
        GradientDrawable d=new GradientDrawable();
        d.setColor(color);d.setCornerRadius(dp(radius));return d;
    }
    private void surface(View v,int fill,int stroke,int radius){
        GradientDrawable shape=bg(fill,radius);
        if(stroke!=0)shape.setStroke(dp(1),stroke);
        v.setBackground(new RippleDrawable(ColorStateList.valueOf(0x24006b62),shape,null));
    }
    private LinearLayout layout(boolean vertical){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(vertical?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        if(!vertical)l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    private TextView text(String value,int size,boolean bold){
        TextView t=new TextView(this);
        t.setText(value);t.setTextColor(DARK);t.setTextSize(size);
        t.setTypeface(bold?strong:regular);t.setGravity(Gravity.CENTER_VERTICAL);
        t.setIncludeFontPadding(false);
        return t;
    }
    private void add(View v,int margin){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(MATCH_PARENT,WRAP_CONTENT);
        p.topMargin=dp(margin);page.addView(v,p);
    }
    private void title(String s){
        TextView title=text(s,15,true);
        if(Build.VERSION.SDK_INT>=28)title.setAccessibilityHeading(true);
        add(title,16);
    }
    private LinearLayout pair(){
        LinearLayout row=layout(stackFields);
        add(row,10);return row;
    }
    private void field(LinearLayout row,View item){
        LinearLayout.LayoutParams p=stackFields
            ?new LinearLayout.LayoutParams(MATCH_PARENT,WRAP_CONTENT)
            :new LinearLayout.LayoutParams(0,MATCH_PARENT,1);
        if(row.getChildCount()>0){
            if(stackFields)p.topMargin=dp(8);else p.setMarginStart(dp(10));
        }
        row.addView(item,p);
    }
    private TextView pick(String label){
        TextView v=text("",15,true);
        v.setHint(label);
        surface(v,Color.WHITE,LINE,15);
        v.setPadding(dp(13),dp(9),dp(11),dp(9));v.setMinHeight(dp(60));
        v.setMaxLines(3);v.setEllipsize(TextUtils.TruncateAt.END);
        v.setCompoundDrawablePadding(dp(5));
        v.setCompoundDrawablesRelativeWithIntrinsicBounds(0,0,R.drawable.selector_chevron,0);
        return v;
    }
    private void value(TextView item,String value){
        String caption=item.getHint().toString();
        SpannableString label=new SpannableString(caption+"\n"+value);
        label.setSpan(new android.text.style.ForegroundColorSpan(MUTED),0,caption.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        label.setSpan(new android.text.style.RelativeSizeSpan(.82f),0,caption.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        item.setText(label);item.setContentDescription(caption+", "+value);
    }
    private void msg(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    private JSONObject selected(){return controls.get(rc).optJSONArray("buttons").optJSONObject(bc);}
    private void put(String k,Object v){
        try{style.put(k,v);}catch(JSONException e){throw new IllegalArgumentException(e);}
    }
    private IrCarrier.Plan phonePlan(){
        if(!style.optBoolean("phone"))return null;
        return new WidgetBridge(this).irPolicy().plan(selected().optInt("hz",38000));
    }
    private void values(boolean change){
        JSONObject b=selected();
        boolean rf=b.optBoolean("rf");
        if(change)put("phone",!rf&&phoneAvailable&&!WidgetBridge.hasProfile(this));
        if(rf||!phoneAvailable)put("phone",false);
        String name=controls.get(rc).optString("name");
        String key=b.optString("name");
        String source=style.optBoolean("phone")?"Teléfono":"L20";
        value(device,name);value(button,key);value(sender,source);
        sender.setVisibility(!rf&&phoneAvailable?View.VISIBLE:View.GONE);
        action.setText(key);
        IrCarrier.Plan plan=phonePlan();
        String note=(rf?"Radiofrecuencia":"Infrarrojos")+"  ·  "+source;
        if(plan!=null){
            switch(plan.kind){
                case ADJUST:case EXTENDED:note+="\n"+plan.requested+" → "+plan.nearest+" Hz";break;
                case EXACT:note+="\n"+plan.requested+" Hz";break;
                case TRIAL:note+="\nRequiere ajuste ampliado";break;
                case UNSUPPORTED:note+="\nFrecuencia no compatible";break;
                default:break;
            }
        }
        protocol.setText(note);
        put("id",b.optString("id"));
        put("description",name+" · "+key);
        if(change&&!customIcon)put("icon",rf?0:1);
        refresh();
    }
    private void select(boolean remote){
        JSONArray list=controls.get(rc).optJSONArray("buttons");
        String[] names=new String[remote?controls.size():list.length()];
        for(int i=0;i<names.length;i++){
            JSONObject item=remote?controls.get(i):list.optJSONObject(i);
            names[i]=item.optString("name")+(remote?"":item.optBoolean("rf")?" · RF":" · IR");
        }
        new AlertDialog.Builder(this).setTitle(remote?"Elegir dispositivo":"Elegir botón")
            .setSingleChoiceItems(names,remote?rc:bc,(d,i)->{
                if(remote?rc!=i:bc!=i){
                    if(remote){rc=i;bc=0;}else bc=i;
                    values(true);
                }
                d.dismiss();
            }).setNegativeButton("Cancelar",null).show();
    }

    private static String hex(int color){return String.format(Locale.ROOT,"#%06X",color&0xffffff);}
    private void showColor(TextView picker,int color){
        value(picker,hex(color));
        GradientDrawable dot=bg(color,14);
        dot.setStroke(dp(1),0x28000000);dot.setSize(dp(24),dp(24));
        picker.setCompoundDrawablesRelativeWithIntrinsicBounds(dot,null,null,null);
        picker.setCompoundDrawablePadding(dp(10));
    }
    private void drawPreview(){
        preview.setImageBitmap(WidgetArt.image(style,false));
        preview.setContentDescription("Vista previa, "+style.optString("description")+", "+style.optString("label",""));
    }
    private void refresh(){
        int ink=style.optInt("ink",WidgetArt.MINT),fill=style.optInt("bg",WidgetArt.DARK);
        boolean transparent=style.optInt("shape")==2;
        // Keep the silhouette visible for both light and dark home-screen buttons.
        int backdrop=Color.luminance(transparent?ink:fill)>.35f?0xff324855:0xffd6eee9;
        preview.setBackground(bg(backdrop,20));
        drawPreview();
        for(int i=0;i<icons.size();i++){
            ImageView v=icons.get(i);
            boolean chosen=i==style.optInt("icon");
            v.setSelected(chosen);
            surface(v,chosen?MINT:Color.WHITE,chosen?GREEN:0,14);
        }
        showColor(background,fill);showColor(foreground,ink);
        background.setVisibility(transparent?View.GONE:View.VISIBLE);
        double a=Color.luminance(ink)+.05,b=Color.luminance(fill)+.05;
        boolean lowContrast=!transparent&&Math.max(a,b)/Math.min(a,b)<3;
        warning.setText(ink==fill?"Elige colores distintos para el icono y el fondo."
            :"Hay poco contraste. Prueba un color más claro u oscuro.");
        warning.setVisibility(lowContrast?View.VISIBLE:View.GONE);
    }

    private void color(String key){
        boolean isBg=key.equals("bg");
        int initial=style.optInt(key,isBg?WidgetArt.DARK:WidgetArt.MINT);
        LinearLayout content=layout(true);
        content.setFocusableInTouchMode(true);
        content.setPadding(dp(20),dp(8),dp(20),dp(4));
        TextView sample=text("Color personalizado",14,true);
        sample.setGravity(Gravity.CENTER);sample.setMinHeight(dp(48));
        content.addView(sample);
        EditText input=new EditText(this);
        input.setSingleLine();input.setHint("#RRGGBB");input.setTypeface(strong);
        input.setContentDescription("Código hexadecimal, seis caracteres");
        input.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        input.setImeOptions(EditorInfo.IME_ACTION_DONE);
        input.setSelectAllOnFocus(true);
        int[] palette=WidgetArt.COLORS;
        List<TextView> swatches=new ArrayList<>();
        LinearLayout row=null;
        for(int i=0;i<palette.length;i++){
            if(i%3==0){row=layout(false);content.addView(row);}
            int c=palette[i];
            TextView option=text("",22,true);
            option.setContentDescription(COLOR_NAMES[i]+", "+hex(c));option.setGravity(Gravity.CENTER);
            option.setTextColor(Color.luminance(c)>.18f?Color.BLACK:Color.WHITE);
            surface(option,c,0x20000000,14);
            option.setOnClickListener(v->{
                input.setText(hex(c));
                input.setSelection(input.length());
            });
            LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,dp(48),1);
            p.setMargins(dp(3),dp(7),dp(3),0);row.addView(option,p);
            swatches.add(option);
        }
        TextView caption=text("Código hexadecimal",14,true);
        caption.setPadding(0,dp(16),0,0);content.addView(caption);content.addView(input);
        input.addTextChangedListener(new Changed(){
            public void afterTextChanged(Editable s){
                Integer c=parseHex(s);
                input.setError(null);
                String name="Personalizado";
                for(int i=0;i<swatches.size();i++){
                    boolean chosen=c!=null&&palette[i]==c;
                    TextView v=swatches.get(i);
                    v.setSelected(chosen);v.setText(chosen?"✓":"");
                    if(chosen)name=COLOR_NAMES[i];
                }
                sample.setBackground(bg(c==null?BG:c,14));
                sample.setTextColor(c==null||Color.luminance(c)>.18f?Color.BLACK:Color.WHITE);
                sample.setText(c==null?"Usa seis dígitos, por ejemplo #006B62":name+"   "+hex(c));
            }
        });
        input.setText(hex(initial));
        ScrollView scroll=new ScrollView(this);scroll.addView(content);
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle(isBg?"Color de fondo":"Color del icono")
            .setView(scroll).setPositiveButton("Aplicar",null).setNegativeButton("Cancelar",null).show();
        Button apply=dialog.getButton(DialogInterface.BUTTON_POSITIVE);
        apply.setOnClickListener(v->{
            Integer c=parseHex(input.getText());
            if(c==null){input.setError("Escribe un color como #006B62");input.requestFocus();return;}
            put(key,c);refresh();dialog.dismiss();
        });
        input.setOnEditorActionListener((v,id,event)->id==EditorInfo.IME_ACTION_DONE&&apply.performClick());
    }
    private static Integer parseHex(CharSequence s){
        String code=s.toString().trim();
        if(!code.matches("#?[0-9a-fA-F]{6}"))return null;
        return Color.parseColor(code.startsWith("#")?code:"#"+code);
    }
    private abstract static class Changed implements TextWatcher{
        public void beforeTextChanged(CharSequence s,int start,int count,int after){}
        public void onTextChanged(CharSequence s,int start,int before,int count){}
    }
    @Override protected void onCreate(Bundle saved){
        super.onCreate(saved);
        setResult(RESULT_CANCELED);
        widget=getIntent().getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,0);
        adding=RemoteWidget.EDIT.equals(getIntent().getAction())&&widget==0;
        if(!adding&&!RemoteWidget.owns(this,widget)){finish();return;}
        style=RemoteWidget.style(this,widget);
        editing=!adding&&style.has("id");
        if(saved!=null)try{style=new JSONObject(saved.getString("style","{}"));}catch(Exception ignored){}
        String target=style.optString("id",getIntent().getStringExtra("id"));
        try{
            phoneAvailable=WidgetBridge.hasIr(this);
            JSONArray all=RemoteWidget.controls(this);
            for(int i=0;i<all.length();i++){
                JSONObject r=all.getJSONObject(i);JSONArray bs=r.getJSONArray("buttons");
                if(bs.length()==0)continue;
                for(int j=0;j<bs.length();j++){
                    JSONObject b=bs.getJSONObject(j);
                    if(target==null?b.optBoolean("fav"):target.equals(b.optString("id"))){rc=controls.size();bc=j;}
                }
                controls.add(r);
            }
        }catch(Exception e){msg("Abre X04G Remote para revisar la biblioteca.");finish();return;}
        if(controls.isEmpty()){msg("Primero agrega un control con botones en X04G Remote.");finish();return;}
        customIcon=saved==null?style.has("icon"):saved.getBoolean("customIcon");
        build();
    }
    @Override protected void onSaveInstanceState(Bundle b){
        super.onSaveInstanceState(b);b.putString("style",style.toString());b.putBoolean("customIcon",customIcon);
    }
    private Typeface face(int weight) {
        try{
            Typeface type=new Typeface.Builder(getAssets(),"flutter_assets/fonts/Manrope.ttf")
                .setFontVariationSettings("'wght' "+weight).setWeight(weight).build();
            if(type!=null)return type;
        }catch(RuntimeException ignored){}
        return weight>=700?Typeface.DEFAULT_BOLD:Typeface.DEFAULT;
    }
    private void build(){
        regular=face(500);
        strong=face(750);
        int width=getResources().getConfiguration().screenWidthDp;
        float scale=getResources().getConfiguration().fontScale;
        stackFields=width/scale<340;
        LinearLayout root=layout(true);
        root.setFocusableInTouchMode(true);
        root.setBackgroundColor(BG);
        int side=dp(width<330?10:16);
        root.setPadding(side,0,side,dp(8));
        if(Build.VERSION.SDK_INT<35){
            getWindow().setStatusBarColor(BG);getWindow().setNavigationBarColor(BG);
        }
        if(Build.VERSION.SDK_INT>=30){
            getWindow().setDecorFitsSystemWindows(false);
            root.post(()->{
                WindowInsetsController bars=root.getWindowInsetsController();
                int light=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                if(bars!=null)bars.setSystemBarsAppearance(light,light);
            });
        }else{
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        }

        LinearLayout header=layout(false);header.setMinimumHeight(dp(60));
        TextView back=text("←",25,true);
        back.setGravity(Gravity.CENTER);back.setContentDescription("Volver sin guardar");
        surface(back,BG,0,24);back.setOnClickListener(v->finish());
        header.addView(back,dp(48),dp(48));
        TextView top=text(editing?"Editar widget":"Nuevo widget",21,true);
        header.addView(top,new LinearLayout.LayoutParams(0,WRAP_CONTENT,1));
        TextView badge=text("1 × 1",13,true);badge.setTextColor(GREEN);badge.setBackground(bg(0xffd7f3eb,12));
        badge.setPadding(dp(11),dp(6),dp(11),dp(6));
        badge.setContentDescription("Una casilla de la pantalla de inicio");
        header.addView(badge);root.addView(header);
        ScrollView scroll=new ScrollView(this);scroll.setVerticalScrollBarEnabled(false);
        root.addView(scroll,new LinearLayout.LayoutParams(MATCH_PARENT,0,1));
        page=layout(true);scroll.addView(page);
        page.setPadding(0,0,0,dp(14));

        hero=layout(false);hero.setBackground(bg(DARK,22));
        hero.setPadding(dp(12),dp(12),dp(12),dp(12));
        preview=new ImageView(this);preview.setPadding(dp(5),dp(5),dp(5),dp(5));
        hero.addView(preview,dp(78),dp(78));
        LinearLayout info=layout(true);info.setPadding(dp(14),0,0,0);
        TextView heading=text("Vista previa",13,true);heading.setTextColor(MINT);
        action=text("",18,true);action.setTextColor(Color.WHITE);
        action.setPadding(0,dp(3),0,dp(3));action.setMaxLines(2);action.setEllipsize(TextUtils.TruncateAt.END);
        protocol=text("",13,false);protocol.setTextColor(0xffd4e4e6);
        info.addView(heading);info.addView(action);info.addView(protocol);hero.addView(info);
        boolean pinPreview=getResources().getConfiguration().screenHeightDp/scale>=660;
        if(pinPreview){
            LinearLayout.LayoutParams hp=new LinearLayout.LayoutParams(MATCH_PARENT,WRAP_CONTENT);
            root.addView(hero,1,hp);
        }else add(hero,2);

        LinearLayout choices=pair();
        device=pick("Dispositivo");button=pick("Botón");sender=pick("Emisor IR");
        field(choices,device);field(choices,button);add(sender,10);
        device.setOnClickListener(v->select(true));
        button.setOnClickListener(v->select(false));
        sender.setOnClickListener(v->new AlertDialog.Builder(this).setTitle("Emisor infrarrojo")
            .setSingleChoiceItems(new String[]{"L20","Teléfono"},style.optBoolean("phone")?1:0,(d,i)->{
                put("phone",i==1);values(false);d.dismiss();
            }).setNegativeButton("Cancelar",null).show());

        title("Icono");
        iconGrid(width);
        title("Forma");
        shapeChoices();
        LinearLayout colors=pair();
        background=pick("Fondo");foreground=pick("Icono");
        field(colors,background);field(colors,foreground);
        background.setOnClickListener(v->color("bg"));
        foreground.setOnClickListener(v->color("ink"));
        warning=text("",14,true);warning.setTextColor(0xff944411);
        warning.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);add(warning,8);

        sizeAndLabel();
        values(!style.has("icon"));
        TextView note=text("Un toque en el widget envía la orden.",13,false);
        note.setTextColor(MUTED);note.setGravity(Gravity.CENTER);
        note.setPadding(0,dp(7),0,dp(7));root.addView(note);
        Button ok=new Button(this);ok.setAllCaps(false);ok.setText(adding?"Añadir al inicio":"Guardar widget");
        ok.setTextSize(16);ok.setTypeface(strong);ok.setMinHeight(dp(52));
        surface(ok,GREEN,0,18);ok.setTextColor(Color.WHITE);
        ok.setStateListAnimator(null);ok.setElevation(0);
        ok.setOnClickListener(v->save());root.addView(ok,MATCH_PARENT,WRAP_CONTENT);
        root.setOnApplyWindowInsetsListener((v,insets)->{
            if(Build.VERSION.SDK_INT>=30){
                Insets safe=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout()|WindowInsets.Type.ime());
                v.setPadding(side+safe.left,safe.top,side+safe.right,dp(8)+safe.bottom);
            }
            return insets;
        });
        root.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{
            int space=b-t-v.getPaddingTop()-v.getPaddingBottom();
            if(pinPreview)hero.setVisibility(space<dp(440)?View.GONE:View.VISIBLE);
            note.setVisibility(space<dp(360)?View.GONE:View.VISIBLE);
            header.setVisibility(space<dp(260)?View.GONE:View.VISIBLE);
            ok.setVisibility(space<dp(180)?View.GONE:View.VISIBLE);
        });
        setContentView(root);
    }
    private void iconGrid(int width){
        int columns=width>=320?6:4;
        LinearLayout row=null;
        for(int i=0;i<WidgetArt.ICONS.length;i++){
            if(i%columns==0){row=layout(false);add(row,6);}
            int index=i;
            JSONObject art=new JSONObject();
            try{art.put("icon",i).put("shape",2).put("ink",DARK);}
            catch(JSONException e){throw new IllegalArgumentException(e);}
            ImageView option=new ImageView(this);
            option.setContentDescription(WidgetArt.ICONS[i]);option.setTooltipText(WidgetArt.ICONS[i]);
            option.setImageBitmap(WidgetArt.image(art,false));
            option.setPadding(dp(3),dp(3),dp(3),dp(3));
            option.setOnClickListener(x->{put("icon",index);customIcon=true;refresh();});
            LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,dp(48),1);
            if(width>=350&&i%columns!=0)p.setMarginStart(dp(6));
            row.addView(option,p);icons.add(option);
        }
    }
    private void shapeChoices(){
        RadioGroup group=new RadioGroup(this);
        group.setOrientation(stackFields?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        String[] names={"Círculo","Cuadro","Sin fondo"};
        for(int i=0;i<names.length;i++){
            RadioButton v=new RadioButton(this);
            v.setId(View.generateViewId());v.setButtonDrawable(null);
            v.setText(names[i]);v.setTextSize(14);v.setTypeface(strong);
            v.setGravity(Gravity.CENTER);v.setMinHeight(dp(48));
            v.setPadding(dp(4),dp(6),dp(4),dp(6));
            v.setOnCheckedChangeListener((view,chosen)->{
                surface(view,chosen?GREEN:Color.WHITE,chosen?GREEN:LINE,14);
                view.setTextColor(chosen?Color.WHITE:DARK);
            });
            surface(v,Color.WHITE,LINE,14);v.setTextColor(DARK);
            RadioGroup.LayoutParams p=stackFields
                ?new RadioGroup.LayoutParams(MATCH_PARENT,WRAP_CONTENT)
                :new RadioGroup.LayoutParams(0,MATCH_PARENT,1);
            if(i>0){if(stackFields)p.topMargin=dp(5);else p.setMarginStart(dp(5));}
            group.addView(v,p);
            if(style.optInt("shape")==i)v.setChecked(true);
        }
        group.setOnCheckedChangeListener((g,id)->{
            put("shape",g.indexOfChild(g.findViewById(id)));refresh();
        });
        add(group,7);
    }
    private void sizeAndLabel(){
        LinearLayout row=layout(false);
        row.addView(text("Tamaño del icono",15,true),new LinearLayout.LayoutParams(0,WRAP_CONTENT,1));
        int scale=style.optInt("scale",100);
        TextView number=text(scale+" %",14,true);number.setTextColor(GREEN);
        row.addView(number);add(row,15);
        SeekBar size=new SeekBar(this);size.setMin(65);size.setMax(125);size.setProgress(scale);
        size.setContentDescription("Tamaño del icono, en porcentaje");
        size.setThumbTintList(ColorStateList.valueOf(GREEN));
        size.setProgressTintList(ColorStateList.valueOf(GREEN));
        size.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar b){}
            public void onStopTrackingTouch(SeekBar b){}
            public void onProgressChanged(SeekBar b,int p,boolean user){
                if(user){put("scale",p);number.setText(p+" %");drawPreview();}
            }
        });
        page.addView(size,MATCH_PARENT,dp(48));
        TextView heading=text("Etiqueta opcional",15,true);add(heading,6);
        EditText label=new EditText(this);label.setSingleLine();label.setHint("Hasta 10 caracteres");
        label.setId(View.generateViewId());heading.setLabelFor(label.getId());
        label.setText(style.optString("label"));label.setTextSize(15);label.setTypeface(regular);
        label.setTextColor(DARK);label.setHintTextColor(MUTED);label.setImeOptions(EditorInfo.IME_ACTION_DONE);
        label.setFilters(new InputFilter[]{new InputFilter.LengthFilter(10)});
        label.setMinHeight(dp(52));label.setPadding(dp(14),dp(8),dp(14),dp(8));
        surface(label,Color.WHITE,LINE,14);
        label.setOnFocusChangeListener((v,focused)->surface(v,Color.WHITE,focused?GREEN:LINE,14));
        label.addTextChangedListener(new Changed(){
            public void afterTextChanged(Editable s){put("label",s.toString().trim());drawPreview();}
        });
        add(label,6);
    }
    private void save(){
        if(style.optString("id").isEmpty()){msg("Abre X04G Remote para actualizar tus controles.");return;}
        IrCarrier.Plan plan=phonePlan();
        if(plan!=null&&plan.output(0)==0){
            msg(plan.kind==IrCarrier.Kind.TRIAL
                ?"Prueba la tecla en la app. Si funciona, activa Ajuste ampliado en Dispositivos."
                :plan.message());
            return;
        }
        if(style.optInt("shape")!=2&&style.optInt("bg",WidgetArt.DARK)==style.optInt("ink",WidgetArt.MINT)){
            msg("Elige colores distintos para el icono y el fondo.");return;
        }
        put("token",UUID.randomUUID().toString());
        if(adding){
            try{if(RemoteWidget.requestPin(this,style)){finish();return;}}
            catch(RuntimeException ignored){}
            new AlertDialog.Builder(this).setTitle("Añadir desde el escritorio")
                .setMessage("Mantén pulsado el escritorio, abre Widgets y elige X04G · Botón. Configúralo al colocar la pieza.")
                .setPositiveButton("Listo",(d,i)->finish()).show();
        }else{
            RemoteWidget.save(this,widget,style);
            setResult(RESULT_OK,new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,widget));
            finish();
        }
    }
}

