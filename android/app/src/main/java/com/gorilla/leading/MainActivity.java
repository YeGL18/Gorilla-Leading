package com.gorilla.leading;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.ColorDrawable;
import android.os.*;
import android.net.Uri;
import android.provider.MediaStore;
import android.text.InputFilter;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.text.Editable;
import android.view.*;
import android.widget.*;
import androidx.activity.*;
import androidx.annotation.NonNull;
import androidx.core.view.*;
import androidx.core.content.FileProvider;
import androidx.window.java.layout.WindowInfoTrackerCallbackAdapter;
import androidx.window.layout.WindowInfoTracker;
import androidx.window.layout.WindowLayoutInfo;
import com.qmdeve.liquidglass.widget.LiquidGlassView;
import org.json.*;
import java.io.File;
import java.io.IOException;
import java.util.*;
import java.util.concurrent.*;

public class MainActivity extends ComponentActivity {
    private Api api; private FrameLayout root,capture; private PageHost pages;
    private LinearLayout content,body,footer,messagesPanel,headerActions;
    private ScrollView scroll; private FrameLayout tabBar; private View tabPill;
    private EditText replyInput;private Button replySend;private final List<Button> replyTemplates=new ArrayList<>();
    private boolean resumed=false,polling=false;private String lastInboxJSON="",lastThreadJSON="";
    private final Handler live=new Handler(Looper.getMainLooper());
    private final Runnable poll=new Runnable(){public void run(){refreshVisibleConversation();if(resumed)live.postDelayed(this,5000);}};
    private TextView notice;private final ExecutorService io=Executors.newSingleThreadExecutor();
    private String screen="home", threadId="", plate="";private JSONArray currentMessages=new JSONArray();
    private String tabFocus="home";
    private OrbBackground orbs;
    private LiquidGlassView liveTabGlass;
    private AppUpdates updates;
    private DrivingHome driving;
    private CommunityScanner communityScanner;
    private Button platePhoto;
    private String plateCaptureName;
    private static final int COMMUNITY_CAMERA = 21, COMMUNITY_PHOTO = 22;
    private final ArrayDeque<ScreenState> history=new ArrayDeque<>();
    private final Map<String,ScreenState> tabPages=new HashMap<>();
    private final Map<String,ReplyDraft> replyDrafts=new HashMap<>();
    private final List<ImageView> tabIcons=new ArrayList<>();
    private final List<TextView> tabLabels=new ArrayList<>();
    private View previousPage;
    private boolean backPreview=false,transitioning=false,previewMode=false,tabGlassActive=false;
    private boolean speedImmersive;
    private WindowInfoTrackerCallbackAdapter windowTracker;
    private WindowLayoutInfo windowFeatures;
    private final androidx.core.util.Consumer<WindowLayoutInfo> windowListener = this::onWindowLayoutInfo;
    private FoldLayout fold = FoldLayout.COMPACT;
    private LinearLayout tabRow;
    private FrameLayout foldHome, mapRail;
    private View foldScrim;
    private String backdropKey = "";
    private int backEdge=0,systemTop=0,systemBottom=0,systemLeft=0,systemRight=0,keyboardBottom=0;
    private String displayedTab="home";

    private final class ScreenState {
        String name=screen, focus=displayedTab, thread=threadId, recipient=plate;
        LinearLayout page=content, list=body, bottom=footer, messages=messagesPanel, actions=headerActions;
        ScrollView scroller=scroll;
        TextView status=notice;
        EditText editor=replyInput;
        Button send=replySend;
        List<Button> templates=new ArrayList<>(replyTemplates);
        String inboxJSON=lastInboxJSON, threadJSON=lastThreadJSON;
        JSONArray records=currentMessages;
    }
    private String lastSendPayload="";
    private String sendKey=UUID.randomUUID().toString(),sendText="留意入返咪錶";private boolean busy=false;private int generation=0;
    interface Work {JSONObject run() throws Exception;}
    interface Done {void accept(JSONObject result) throws Exception;}

    /** 預測性返回：主頁放手俾系統（退回首頁），其他頁做縮放預覽。 */
    private final OnBackPressedCallback back=new OnBackPressedCallback(false){
        @Override public void handleOnBackStarted(@NonNull BackEventCompat event){if(transitioning||driving.boundaryEditing())return;content.animate().cancel();finishBackPreview();prepareBack(event.getSwipeEdge());}
        @Override public void handleOnBackPressed(){navigateBack();}
        @Override public void handleOnBackProgressed(@NonNull BackEventCompat event){
            if(content==null||transitioning||driving.boundaryEditing())return;
            if(!backPreview)prepareBack(event.getSwipeEdge());
            float p=event.getProgress();
            content.setScaleX(1f-.06f*p);content.setScaleY(1f-.06f*p);
            content.setTranslationX((backEdge==0?1:-1)*p*dp(68));pages.invalidate();
        }
        @Override public void handleOnBackCancelled(){
            if(!transitioning)cancelBack();
        }
    };

    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        EdgeToEdge.enable(this);
        {WindowManager.LayoutParams w=getWindow().getAttributes();w.layoutInDisplayCutoutMode=WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;getWindow().setAttributes(w);}
        getWindow().setStatusBarContrastEnforced(false);
        getWindow().setNavigationBarContrastEnforced(false);
        api=new Api(this);getOnBackPressedDispatcher().addCallback(this,back);
        orbs=new OrbBackground(getResources().getDisplayMetrics().density);
        driving=new DrivingHome(this,state);
        createShell();
        updates=new AppUpdates(this,api);updates.check(false);
        if(!api.session.token().isEmpty()&&api.session.userId().isEmpty()){
            String origin=api.session.baseUrl();
            io.submit(()->{try{String id=api.call("GET","me/session",null,true).optString("userId");runOnUiThread(()->{if(origin.equals(api.session.baseUrl()))api.session.saveIdentity(id);});}catch(Exception ignored){}});
        }
        PushService.channel(this);PushService.register(this);
        String rootPage=state==null?"home":state.getString("rootDrivingTab","home");
        if(rootPage.equals("settings"))settings();else if(rootPage.equals("speed"))speed();else home();
        if(state!=null&&state.getBoolean("communityScannerOpen")){
            plateCaptureName=state.getString("plateCaptureName");
            community();
        }
        if(state==null)openNotification(getIntent());
    }
    @Override protected void onNewIntent(Intent intent){super.onNewIntent(intent);openNotification(intent);}
    private void openNotification(Intent intent){
        if(DrivingService.OPEN_PARKING.equals(intent.getAction())){showDrivingMap();driving.openParking();return;}
        if("com.gorilla.leading.OPEN_MAP".equals(intent.getAction())){showDrivingMap();return;}
        String id=intent.getStringExtra("threadId");
        if(id!=null&&!api.session.token().isEmpty()){inbox(false);threadId=id;plate="提醒對話";conversation();}
    }
    private void navigateBack(){
        if(transitioning)return;
        if(screen.equals("home")&&driving.endBoundaryDraw()){cancelBack();return;}
        if(speedImmersive&&driving.exitSpeedImmersive()){cancelBack();return;}
        ScreenState target=history.peek();
        if(target==null)target=tabPages.get("home");
        if(target==null||target.page==content){home();return;}
        final ScreenState destination=target;
        if(backPreview){
            transitioning=true;
            content.animate().translationX((backEdge==0?1:-1)*dp(110)).alpha(0).setDuration(150)
                .withEndAction(()->{transitioning=false;restore(destination);}).start();
        }else restore(destination);
    }

    private void prepareBack(int edge){
        if(transitioning||backPreview||speedImmersive)return;
        ScreenState target=history.peek();if(target==null)target=tabPages.get("home");
        if(target==null||target.page==content)return;
        content.animate().cancel();backEdge=edge;backPreview=true;previousPage=target.page;
        if(previousPage.getParent()==null)pages.addView(previousPage,0,new FrameLayout.LayoutParams(-1,-1));
        previousPage.setVisibility(View.VISIBLE);previousPage.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        content.bringToFront();pages.preview(content,true);
    }

    private void cancelBack(){
        if(content==null)return;
        final LinearLayout current=content;
        current.animate().cancel();current.animate().scaleX(1).scaleY(1).translationX(0).alpha(1).setDuration(200)
            .withEndAction(()->{if(current==content)finishBackPreview();}).start();
    }

    private void finishBackPreview(){
        if(previousPage!=null&&previousPage!=content)previousPage.setVisibility(View.INVISIBLE);
        previousPage=null;backPreview=false;pages.preview(content,false);
    }

    private void restore(ScreenState state){
        if(state.editor==null)new WindowInsetsControllerCompat(getWindow(),root).hide(WindowInsetsCompat.Type.ime());
        if(content!=null){content.animate().cancel();pages.removeView(content);}
        if(!history.isEmpty()&&history.peek()==state)history.pop();else history.clear();
        content=state.page;body=state.list;footer=state.bottom;messagesPanel=state.messages;scroll=state.scroller;headerActions=state.actions;
        notice=state.status;replyInput=state.editor;replySend=state.send;
        replyTemplates.clear();replyTemplates.addAll(state.templates);
        screen=state.name;tabFocus=state.focus;displayedTab=state.focus;threadId=state.thread;plate=state.recipient;
        currentMessages=state.records;lastInboxJSON=state.inboxJSON;lastThreadJSON=state.threadJSON;
        generation++;busy=false;polling=false;
        if(content.getParent()==null)pages.addView(content,new FrameLayout.LayoutParams(-1,-1));
        if(screen.equals("home")){
            View map=driving.homeView(this::community);
            if(map.getParent()!=content)attachDrivingView(map);
        }
        content.setVisibility(View.VISIBLE);content.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_AUTO);
        content.setScaleX(1);content.setScaleY(1);content.setTranslationX(0);content.setTranslationY(0);content.setAlpha(1);content.bringToFront();
        finishBackPreview();notice.setText("");back.setEnabled(!screen.equals("home"));
        updateReplyControls();applyInsets();updateTabSelection(true);refreshDrivingVisibility();refreshVisibleConversation();
    }

    private static boolean isRootTab(String name){return name.equals("home")||name.equals("speed")||name.equals("inbox")||name.equals("settings");}

    private void clearAccountUi(){
        generation++;history.clear();tabPages.clear();replyDrafts.clear();
        pages.removeAllViews();content=null;replyInput=null;currentMessages=new JSONArray();
    }

    private void createShell(){
        root=new FrameLayout(this);root.setBackgroundColor(Ui.BG);
        capture=new FrameLayout(this);capture.setBackground(orbs);root.addView(capture,new FrameLayout.LayoutParams(-1,-1));
        foldHome=new FrameLayout(this);foldHome.setVisibility(View.GONE);capture.addView(foldHome,new FrameLayout.LayoutParams(-1,-1));
        foldScrim=new View(this);foldScrim.setBackgroundColor(0x33000000);foldScrim.setVisibility(View.GONE);
        foldScrim.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        foldScrim.setOnClickListener(v->home());capture.addView(foldScrim,new FrameLayout.LayoutParams(-1,-1));
        pages=new PageHost(this);capture.addView(pages,new FrameLayout.LayoutParams(-1,-1));
        mapRail=new FrameLayout(this);mapRail.setVisibility(View.GONE);root.addView(mapRail,new FrameLayout.LayoutParams(dp(54),-2,Gravity.END|Gravity.TOP));
        tabBar();
        ViewCompat.setOnApplyWindowInsetsListener(root,(v,w)->{
            androidx.core.graphics.Insets sys=w.getInsets(WindowInsetsCompat.Type.systemBars()|WindowInsetsCompat.Type.displayCutout());
            systemTop=sys.top;systemBottom=sys.bottom;systemLeft=sys.left;systemRight=sys.right;keyboardBottom=w.getInsets(WindowInsetsCompat.Type.ime()).bottom;
            applyInsets();return w;
        });
        setContentView(root);
        root.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{
            if(r-l!=or-ol||b-t!=ob-ot)updateFoldLayout();
        });
        windowTracker=new WindowInfoTrackerCallbackAdapter(WindowInfoTracker.getOrCreate(this));
    }

    private void updateFoldLayout(){
        if(root==null||root.getWidth()==0||root.getHeight()==0)return;
        fold=FoldLayout.resolve(windowFeatures,root.getWidth(),root.getHeight(),getResources().getDisplayMetrics().density);
        applyInsets();
        refreshDrivingVisibility();
    }

    void onWindowLayoutInfo(WindowLayoutInfo info){windowFeatures=info;updateFoldLayout();}
    private boolean foldSettings(){return fold.wide()&&tabFocus.equals("settings")&&!drivingPage()&&!screen.equals("conversation");}
    void boundaryBack(boolean editing){if(screen.equals("home"))back.setEnabled(editing);}
    FrameLayout mapRail(){return mapRail;}

    private void applyInsets(){
        if(content==null)return;
        boolean tabs=isTabScreen(screen),keyboard=keyboardBottom>systemBottom+dp(24);
        boolean rail=fold.sideRail()&&!keyboard&&!speedImmersive, settingsPanel=foldSettings();
        boolean leftRail=rail&&fold.leftRail();
        int railLeft=leftRail?dp(76):0,railRight=rail&&!leftRail?dp(76):0;
        int bottom=drivingPage()?systemBottom+dp(speedImmersive||rail?8:88):tabs&&!keyboard?0:Math.max(systemBottom,keyboardBottom)+dp(10);
        boolean dark=(drivingPage()||groupedScreen(screen))&&driving.dark();
        boolean sheet=communitySheet(screen);
        pages.setBackgroundColor(sheet?(dark?0xff080809:0xff85858b):Color.TRANSPARENT);
        DrivingPalette palette=drivingPage()?driving.palette():DrivingPalette.pick("classic",false,0);
        if(!palette.key().equals(backdropKey)){
            backdropKey=palette.key();
            orbs.configure(palette);
            root.setBackgroundColor(palette.top());
            getWindow().setBackgroundDrawable(new ColorDrawable(palette.top()));
        }
        WindowInsetsControllerCompat systemBars=new WindowInsetsControllerCompat(getWindow(),root);
        systemBars.setAppearanceLightStatusBars(!dark);
        systemBars.setAppearanceLightNavigationBars(!dark);
        int width=root.getWidth()>0?root.getWidth():getResources().getDisplayMetrics().widthPixels;
        int horizontal=Math.max(dp(20),(width-systemLeft-systemRight-dp(680))/2);
        int side=drivingPage()?(fold.wide()?dp(16):Math.max(dp(16),(width-systemLeft-systemRight-dp(820))/2)):horizontal;
        int drivingTop=systemTop+dp(12);
        int leading=side+systemLeft+railLeft, trailing=side+systemRight+railRight;
        foldScrim.setVisibility(settingsPanel?View.VISIBLE:View.GONE);
        if(settingsPanel){
            View home=driving.homeView(this::community);
            if(home.getParent()!=foldHome){
                if(home.getParent() instanceof ViewGroup parent)parent.removeView(home);
                foldHome.addView(home,new FrameLayout.LayoutParams(-1,-1));
            }
            foldHome.setPadding(dp(16)+systemLeft+railLeft,drivingTop,dp(16)+systemRight+railRight,systemBottom+dp(rail?8:88));
            foldHome.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
            foldHome.setVisibility(View.VISIBLE);
            int paneWidth=fold.book()?width-fold.hingeEnd()-systemRight-dp(24):width/2-dp(32);
            var panel=new FrameLayout.LayoutParams(fold.adjacent()?Math.min(dp(460),paneWidth):Math.min(dp(520),width-dp(24)-railRight),-1,Gravity.TOP|Gravity.RIGHT);
            panel.setMargins(0,fold.tabletop()?fold.hingeEnd()+dp(8):drivingTop,systemRight+railRight+dp(12),systemBottom+dp(rail?14:88));
            content.setLayoutParams(panel);
            content.setBackground(Ui.round(dp(30),SettingsList.background(dark)));
            content.setClipToOutline(true);
            content.setPadding(dp(18),dp(12),dp(18),0);
        }else{
            foldHome.setVisibility(View.GONE);
            FrameLayout.LayoutParams pageLayout=(FrameLayout.LayoutParams)content.getLayoutParams();
            int top=sheet?systemTop+dp(38):0;
            if(pageLayout.width!=-1||pageLayout.height!=-1||pageLayout.topMargin!=top||pageLayout.gravity!=-1){
                pageLayout=new FrameLayout.LayoutParams(-1,-1);
                pageLayout.topMargin=top;
                content.setLayoutParams(pageLayout);
            }
            if(groupedScreen(screen)){
                if(sheet){
                    content.setBackground(Ui.round(dp(30),dark?0xff1c1c1e:SettingsList.background(false)));
                    content.setClipToOutline(true);
                }else{
                    content.setBackgroundColor(screen.equals("community")?(dark?Color.BLACK:Color.WHITE):SettingsList.background(dark));
                    content.setClipToOutline(false);
                }
            }else{
                content.setBackgroundColor(Color.TRANSPARENT);
                content.setClipToOutline(false);
            }
            int speedRight=screen.equals("speed")&&fold.book()?Math.max(trailing,width-fold.hingeStart()+dp(8)):trailing;
            int speedBottom=screen.equals("speed")&&fold.tabletop()?Math.max(bottom,root.getHeight()-fold.hingeStart()+dp(8)):bottom;
            content.setPadding(leading,sheet?dp(7):drivingTop,speedRight,speedBottom);
        }
        scroll.setPadding(0,0,0,tabs&&!keyboard&&!rail&&!settingsPanel?systemBottom+dp(100):dp(12));
        int rootHeight=root.getHeight();
        boolean externalTools=rail&&rootHeight>dp(510)&&screen.equals("home");
        int railTop=Math.max(drivingTop,(rootHeight-dp(externalTools?450:192))/2);
        FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)tabBar.getLayoutParams();
        lp.gravity=rail?(leftRail?Gravity.LEFT:Gravity.RIGHT)|Gravity.TOP:Gravity.BOTTOM|Gravity.CENTER_HORIZONTAL;
        lp.topMargin=rail?railTop+dp(externalTools?258:0):0;
        lp.bottomMargin=rail?0:systemBottom+dp(12);
        lp.leftMargin=leftRail?systemLeft+dp(12):0;
        lp.rightMargin=rail&&!leftRail?systemRight+dp(12):0;
        lp.width=rail?dp(64):Math.min(dp(330),Math.max(dp(220),width-systemLeft-systemRight-dp(40)));
        lp.height=dp(rail?192:66);
        tabBar.setLayoutParams(lp);tabBar.setVisibility(tabs&&!keyboard&&!speedImmersive?View.VISIBLE:View.GONE);
        int tabOrientation=rail?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL;
        if(tabRow.getOrientation()!=tabOrientation){
            tabRow.setOrientation(tabOrientation);
            for(int i=0;i<tabRow.getChildCount();i++)tabRow.getChildAt(i).setLayoutParams(rail
                ?new LinearLayout.LayoutParams(-1,0,1):new LinearLayout.LayoutParams(0,-1,1));
            updateTabSelection(false);
        }
        var tools=(FrameLayout.LayoutParams)mapRail.getLayoutParams();
        tools.leftMargin=leftRail?systemLeft+dp(17):0;
        tools.rightMargin=leftRail?0:systemRight+dp(17);
        tools.gravity=(leftRail?Gravity.LEFT:Gravity.RIGHT)|Gravity.TOP;
        tools.topMargin=railTop;
        mapRail.setLayoutParams(tools);
        mapRail.setVisibility(externalTools?View.VISIBLE:View.GONE);
        driving.adapt(fold,externalTools,settingsPanel?dp(16)+systemLeft+railLeft:leading,drivingTop);
    }
    private int dp(int value){return Math.round(value*getResources().getDisplayMetrics().density);}
    private static boolean communitySheet(String name){
        return name.equals("communitySettings")||name.equals("communityInbox")||name.equals("login")||name.equals("plate");
    }
    private static boolean groupedScreen(String name){
        return name.equals("settings")||name.equals("community")||communitySheet(name)||name.equals("drivingSettings");
    }
    private static boolean isTabScreen(String name){
        return !name.equals("conversation")&&!name.equals("community")&&!communitySheet(name);
    }
    private boolean drivingPage(){return screen.equals("home")||screen.equals("speed");}
    void speedImmersive(boolean enabled){
        if(!screen.equals("speed")||speedImmersive==enabled)return;
        speedImmersive=enabled;
        WindowInsetsControllerCompat controller=new WindowInsetsControllerCompat(getWindow(),root);
        if(enabled){
            controller.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            controller.hide(WindowInsetsCompat.Type.systemBars());
        }else controller.show(WindowInsetsCompat.Type.systemBars());
        applyInsets();
    }

    private void refreshDrivingVisibility(){
        boolean drives=drivingPage();
        if(communityScanner!=null){
            communityScanner.show(resumed&&screen.equals("community"),api.session.onboarded());
            if(screen.equals("home"))communityScanner.clearPhoto();
            boolean photoEnabled=api.session.onboarded()&&communityScanner.hasCameraAccess();
            platePhoto.setEnabled(photoEnabled);
            platePhoto.setAlpha(photoEnabled?1:.55f);
        }
        driving.setVisible(resumed&&(drives||foldSettings()),screen.equals("home")||foldSettings());
        boolean plain=drives||groupedScreen(screen);
        if(resumed&&!plain)orbs.start();else orbs.stop();
        if(liveTabGlass!=null){
            int glassVisibility=plain?View.GONE:View.VISIBLE;
            if(liveTabGlass.getVisibility()!=glassVisibility){
                liveTabGlass.setVisibility(glassVisibility);
            }
        }
        if(plain)tabBar.setBackground(Ui.roundStroke(dp(32),driving.dark()?0xde222934:0xeaf0f5f7,
            dp(1),driving.dark()?0x40ffffff:0x96ffffff));
        else tabBar.setBackground(tabGlassActive?null:Ui.glassFallback(dp(32)));
    }

    private void page(String title,String name){page(title,name,isTabScreen(name));}
    private void page(String title,String name,boolean tabs){
        finishBackPreview();
        transitioning=false;
        if(content!=null){
            content.animate().cancel();
            if(isRootTab(screen))tabPages.put(screen,new ScreenState());
            if(isRootTab(name)){history.clear();pages.removeAllViews();}
            else if(!screen.equals(name)){history.push(new ScreenState());content.setVisibility(View.INVISIBLE);content.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);}
            else pages.removeView(content);
        }
        screen=name;busy=false;generation++;replyInput=null;replySend=null;messagesPanel=null;replyTemplates.clear();lastInboxJSON="";lastThreadJSON="";
        displayedTab=tabFocus;
        back.setEnabled(!name.equals("home"));
        content=new LinearLayout(this);content.setOrientation(LinearLayout.VERTICAL);
        pages.addView(content,new FrameLayout.LayoutParams(-1,-1));
        if(groupedScreen(name)){
            content.setBackgroundColor(SettingsList.background(driving.dark()));
            groupedHeader(title,name);
        }else{
        if(!name.equals("home")){
            TextView backLink=new TextView(this);backLink.setText("‹ 返回");backLink.setTextSize(15);backLink.setTextColor(Ui.INK);backLink.setTypeface(null,Typeface.BOLD);
            backLink.setBackground(Ui.rippleStroke(dp(22),0xBFFFFFFF,dp(1),0x28FFFFFF));Ui.pressFeedback(backLink);
            backLink.setPadding(dp(14),dp(7),dp(14),dp(7));backLink.setOnClickListener(v->navigateBack());
            LinearLayout backWrap=new LinearLayout(this);backWrap.setGravity(Gravity.START);backWrap.setPadding(0,dp(8),dp(12),dp(10));backWrap.addView(backLink);content.addView(backWrap);
        }
        LinearLayout brandRow=new LinearLayout(this);brandRow.setGravity(Gravity.CENTER_VERTICAL);
        if(name.equals("home")){
            ImageView mark=new ImageView(this);mark.setImageResource(R.drawable.gorilla_mark);mark.setColorFilter(Ui.INK);
            LinearLayout.LayoutParams markLp=new LinearLayout.LayoutParams(dp(28),dp(28));markLp.rightMargin=dp(10);brandRow.addView(mark,markLp);
        }
        TextView brand=new TextView(this);brand.setText("GORILLA LEADING");brand.setTextSize(11);brand.setLetterSpacing(0);brand.setTextColor(Ui.MUTED);brandRow.addView(brand);content.addView(brandRow);
        LinearLayout titleRow=new LinearLayout(this);titleRow.setGravity(Gravity.CENTER_VERTICAL);
        TextView heading=new TextView(this);heading.setText(driving.local(title));heading.setTextSize(27);heading.setTypeface(null,Typeface.BOLD);heading.setTextColor(Ui.INK);heading.setPadding(0,dp(12),0,dp(12));
        titleRow.addView(heading,new LinearLayout.LayoutParams(0,-2,1));headerActions=new LinearLayout(this);titleRow.addView(headerActions);content.addView(titleRow);
        }
        scroll=new ScrollView(this);scroll.setVerticalScrollBarEnabled(false);body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);scroll.addView(body);
        notice=new TextView(this);notice.setTextSize(13);notice.setTextColor(Ui.MUTED);notice.setPadding(0,dp(8),0,dp(8));
        final TextView statusView=notice;statusView.setVisibility(View.GONE);
        statusView.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence t,int s,int c,int a){}public void onTextChanged(CharSequence t,int s,int b,int c){statusView.setVisibility(t.length()==0?View.GONE:View.VISIBLE);}public void afterTextChanged(Editable t){}});
        footer=new LinearLayout(this);footer.setOrientation(LinearLayout.VERTICAL);
        if(tabs){
            // tab 頁：提示放喺列表上面，列表可以喺膠囊 bar 下面碌過（玻璃折射到內容）
            content.addView(notice);content.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
            scroll.setClipToPadding(false);scroll.setPadding(0,0,0,dp(148));
        }else{
            content.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));content.addView(notice);content.addView(footer);
        }
        scroll.setClipToPadding(false);applyInsets();updateTabSelection(true);refreshDrivingVisibility();
        ViewCompat.requestApplyInsets(root);
        if(name.equals("community")||communitySheet(name))animateCommunityEntry(content);
        else if(name.equals("drivingSettings"))animateSettingsPush(content);
    }

    private void groupedHeader(String title,String name){
        boolean settings=name.equals("settings"), community=name.equals("community");
        int ink=driving.dark()?0xfff5f7fa:Ui.INK;
        boolean sheet=communitySheet(name), plateEntry=name.equals("plate"), large=sheet&&!plateEntry;
        FrameLayout bar=new FrameLayout(this);
        content.addView(bar,new LinearLayout.LayoutParams(-1,dp(settings?62:large?102:54)));
        TextView heading=driving.label(driving.local(title),settings||large?30:17,true);
        heading.setSingleLine(true);
        heading.setEllipsize(TextUtils.TruncateAt.END);
        heading.setTextColor(ink);
        heading.setGravity(settings||large?Gravity.START|Gravity.CENTER_VERTICAL:Gravity.CENTER);
        var titleLayout=new FrameLayout.LayoutParams(-1,large?dp(52):-1,large?Gravity.BOTTOM:Gravity.CENTER);
        if(community){titleLayout.setMarginStart(dp(70));titleLayout.setMarginEnd(dp(96));}
        else if(plateEntry){titleLayout.setMarginStart(dp(76));titleLayout.setMarginEnd(dp(76));}
        else if(!settings&&!sheet){titleLayout.setMarginStart(dp(50));titleLayout.setMarginEnd(dp(50));}
        bar.addView(heading,titleLayout);
        headerActions=new LinearLayout(this);
        int toolbarGravity=sheet?Gravity.TOP:Gravity.CENTER_VERTICAL;
        var actions=new FrameLayout.LayoutParams(-2,dp(48),Gravity.END|toolbarGravity);
        bar.addView(headerActions,actions);
        if(community){
            headerActions.setBackground(Ui.round(dp(24),driving.dark()?0xff19191b:0xffefeff3));
            Button close=driving.control(driving.tr("關閉","Close"),()->animateDismiss(false,this::navigateBack));
            close.setBackground(Ui.ripple(dp(24),driving.dark()?0xff19191b:0xffefeff3));
            bar.addView(close,new FrameLayout.LayoutParams(-2,dp(44),Gravity.START|Gravity.CENTER_VERTICAL));
        }else if(name.equals("drivingSettings")){
            Button backButton=driving.control("‹",driving.tr("返回設定","Back to Settings"),()->animateDismiss(true,this::navigateBack));
            bar.addView(backButton,new FrameLayout.LayoutParams(dp(46),dp(44),Gravity.START|Gravity.CENTER_VERTICAL));
        }else if(plateEntry){
            Button cancel=driving.control(driving.tr("取消","Cancel"),()->animateDismiss(false,this::navigateBack));
            bar.addView(cancel,new FrameLayout.LayoutParams(-2,dp(44),Gravity.START|Gravity.CENTER_VERTICAL));
        }else if(sheet){
            boolean login=name.equals("login");
            Button done=driving.control(login?driving.tr("關閉","Close"):driving.tr("完成","Done"),
                ()->animateDismiss(false,login?this::navigateBack:this::finishCommunitySettings));
            bar.addView(done,new FrameLayout.LayoutParams(-2,dp(44),Gravity.END|Gravity.TOP));
        }
    }

    private void finishCommunitySettings(){
        while(!history.isEmpty()&&!history.peek().name.equals("community")){
            pages.removeView(history.pop().page);
        }
        if(history.isEmpty()){home();community();}else restore(history.peek());
    }

    private void animateDismiss(boolean horizontal,Runnable dismiss){
        if(transitioning)return;
        if(!android.animation.ValueAnimator.areAnimatorsEnabled()){dismiss.run();return;}
        transitioning=true;
        View closing=content;
        var motion=closing.animate().alpha(0).setDuration(160)
            .setInterpolator(new android.view.animation.PathInterpolator(.4f,0,.8f,.45f));
        if(horizontal)motion.translationX((closing.getLayoutDirection()==View.LAYOUT_DIRECTION_RTL?-1:1)*dp(32));
        else motion.translationY(dp(28));
        motion.withEndAction(()->{
            transitioning=false;
            if(content==closing)dismiss.run();
        }).start();
    }

    private void animateSettingsPush(View page){
        if(!android.animation.ValueAnimator.areAnimatorsEnabled())return;
        int direction=page.getLayoutDirection()==View.LAYOUT_DIRECTION_RTL?-1:1;
        page.setTranslationX(direction*dp(32));
        page.setAlpha(.82f);
        page.animate().translationX(0).alpha(1).setDuration(235)
            .setInterpolator(new android.view.animation.PathInterpolator(.2f,.7f,.25f,1)).start();
    }

    private void animateCommunityEntry(View page){
        if(!android.animation.ValueAnimator.areAnimatorsEnabled())return;
        page.setTranslationY(dp(18));
        page.setAlpha(0);
        page.animate().translationY(0).alpha(1).setDuration(240)
            .setInterpolator(new android.view.animation.PathInterpolator(.2f,.7f,.25f,1)).start();
    }

    /** 懸浮膠囊 tab bar：真液態玻璃＋反光邊＋陰影（minSdk 35，全部裝置都有 AGSL）。 */
    private void tabBar(){
        tabBar=new FrameLayout(this);
        FrameLayout.LayoutParams barLp=new FrameLayout.LayoutParams(dp(330),dp(66),Gravity.BOTTOM|Gravity.CENTER_HORIZONTAL);
        barLp.bottomMargin=dp(12);root.addView(tabBar,barLp);
        // 膠囊底色墊底：玻璃初始化失敗兜底用
        tabBar.setBackground(Ui.glassFallback(dp(32)));
        tabBar.setElevation(dp(4));
        try{
            LiquidGlassView glass=new LiquidGlassView(this);
            // 深色染色保留背景透視；折射只集中於邊緣，避免扭曲文字。
            glass.setCornerRadius(dp(33));glass.setBlurRadius(dp(12));glass.setDispersion(0.025f);
            glass.setRefractionHeight(dp(12));glass.setRefractionOffset(dp(18));
            glass.setTintColorRed(.06f);glass.setTintColorGreen(.07f);glass.setTintColorBlue(.09f);glass.setTintAlpha(.58f);
            glass.setDraggableEnabled(false);glass.setElasticEnabled(false);glass.setTouchEffectEnabled(false);
            tabBar.addView(glass,new FrameLayout.LayoutParams(-1,-1));
            // 必須 bind 內容層（唔包含玻璃自己）：bind 容器會成棵 tree 畫入 RenderNode，
            // 包含玻璃會自己錄自己 → 第一 frame 崩潰。
            glass.bind(capture);liveTabGlass=glass;tabBar.setBackground(null);tabGlassActive=true;
        }catch(RuntimeException|LinkageError t){tabBar.removeAllViews();tabGlassActive=false;tabBar.setBackground(Ui.glassFallback(dp(33)));}
        // 幼 rim 令邊緣透鏡一眼睇得出係玻璃（fallback 同真玻璃上面都用得；唔再用厚白反光環）
        View rim=new View(this);rim.setBackground(Ui.glassRim(dp(32)));rim.setClickable(false);rim.setFocusable(false);
        tabBar.addView(rim,new FrameLayout.LayoutParams(-1,-1));
        tabPill=new View(this);tabPill.setBackground(Ui.round(dp(27),0x25FFFFFF));tabBar.addView(tabPill,new FrameLayout.LayoutParams(-2,-2));
        tabRow=new LinearLayout(this);tabRow.setOrientation(LinearLayout.HORIZONTAL);tabBar.addView(tabRow,new FrameLayout.LayoutParams(-1,-1,Gravity.CENTER));
        String[] labels={driving.tr("時速","Speed"),driving.tr("主頁","Home"),driving.tr("設定","Settings")};
        String[] targets={"speed","home","settings"};
        int[] icons={R.drawable.ic_speed,R.drawable.ic_tab_home,R.drawable.ic_tab_settings};
        for(int i=0;i<3;i++){
            final String target=targets[i];final boolean selected=tabFocus.equals(target);
            LinearLayout item=new LinearLayout(this);item.setOrientation(LinearLayout.VERTICAL);item.setGravity(Gravity.CENTER);item.setPadding(0,dp(10),0,dp(8));
            ImageView iconView=new ImageView(this);Drawable icon=Ui.icon(this,icons[i],0xCFFFFFFF);if(icon!=null)iconView.setImageDrawable(icon);tabIcons.add(iconView);
            item.addView(iconView,new LinearLayout.LayoutParams(dp(23),dp(23)));
            TextView label=new TextView(this);label.setText(labels[i]);label.setTextSize(11);label.setGravity(Gravity.CENTER);label.setTextColor(0xCFFFFFFF);label.setTypeface(null,Typeface.BOLD);tabLabels.add(label);
            item.addView(label,new LinearLayout.LayoutParams(-1,-2));
            tabRow.addView(item,new LinearLayout.LayoutParams(0,-1,1));
            item.setContentDescription(labels[i]);Ui.pressFeedback(item);
            item.setOnClickListener(v->{if(busy||transitioning||screen.equals(target))return;driving.endBoundaryDraw();if(target.equals("home"))home();else if(target.equals("speed"))speed();else settings();});
        }
        tabBar.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{if(r-l!=or-ol||b-t!=ob-ot)updateTabSelection(false);});
    }

    private void updateTabSelection(boolean animate){
        tabBar.post(()->{
            boolean rail=tabRow.getOrientation()==LinearLayout.VERTICAL;
            int cell=(rail?tabBar.getHeight():tabBar.getWidth())/3;if(cell<=0)return;
            FrameLayout.LayoutParams pillLp=(FrameLayout.LayoutParams)tabPill.getLayoutParams();
            pillLp.gravity=Gravity.TOP|Gravity.START;pillLp.width=rail?tabBar.getWidth()-dp(10):cell-dp(10);
            pillLp.height=rail?cell-dp(8):dp(54);pillLp.leftMargin=dp(5);pillLp.topMargin=dp(rail?4:6);tabPill.setLayoutParams(pillLp);
            int selected=tabFocus.equals("speed")?0:tabFocus.equals("settings")?2:1;
            tabPill.animate().cancel();
            boolean plain=drivingPage()||groupedScreen(screen);
            boolean light=plain&&!driving.dark();
            tabPill.setBackground(Ui.round(dp(27),light?0xffd5e5ee:0x32ffffff));
            float x=rail?0:selected*cell,y=rail?selected*cell:0;
            if(animate&&android.animation.ValueAnimator.areAnimatorsEnabled())tabPill.animate().translationX(x).translationY(y).setDuration(230).setInterpolator(new android.view.animation.PathInterpolator(.2f,.7f,.25f,1)).start();
            else{tabPill.setTranslationX(x);tabPill.setTranslationY(y);}
            for(int i=0;i<tabIcons.size();i++){
                int color=light?(i==selected?0xff194f75:0xff354657):(i==selected?0xff9bc3ff:0xdfffffff);
                tabIcons.get(i).setColorFilter(color);tabLabels.get(i).setTextColor(color);
                ((View)tabIcons.get(i).getParent()).setSelected(i==selected);
            }
        });
    }

    private void text(String value){TextView v=new TextView(this);v.setText(value);v.setTextSize(16);v.setTextColor(Ui.INK);v.setPadding(0,dp(8),0,dp(8));body.addView(v);}
    private void section(String value){TextView v=new TextView(this);v.setText(value);v.setTextSize(13);v.setTypeface(null,Typeface.BOLD);v.setTextColor(Ui.MUTED);v.setPadding(dp(2),dp(24),0,dp(8));body.addView(v);}
    private void headerAction(int icon,String label,Runnable action){
        boolean dark=groupedScreen(screen)&&driving.dark();
        ImageButton button=new ImageButton(this);button.setImageDrawable(Ui.icon(this,icon,dark?0xfff5f7fa:Ui.INK));button.setContentDescription(label);
        boolean combined=screen.equals("community");
        button.setBackground(Ui.ripple(dp(22),combined?Color.TRANSPARENT:dark?0xff333744:0xBFFFFFFF));button.setBackgroundTintList(null);button.setPadding(dp(10),dp(10),dp(10),dp(10));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(dp(44),dp(44));if(!combined)lp.setMarginStart(dp(4));lp.gravity=Gravity.CENTER_VERTICAL;headerActions.addView(button,lp);Ui.pressFeedback(button);button.setOnClickListener(v->{if(!busy)action.run();});
    }
    private void muted(String value){TextView v=new TextView(this);v.setText(value);v.setTextSize(13);v.setTextColor(Ui.MUTED);v.setPadding(0,dp(6),0,dp(6));body.addView(v);}
    private Button button(String label,Runnable action){Button v=Ui.secondaryButton(this,driving.local(label));LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,dp(52));lp.setMargins(0,dp(5),0,dp(5));body.addView(v,lp);v.setOnClickListener(w->{if(!busy)action.run();});return v;}
    private Button primary(String label,Runnable action){Button v=Ui.primaryButton(this,driving.local(label));LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,dp(52));lp.setMargins(0,dp(5),0,dp(5));body.addView(v,lp);v.setOnClickListener(w->{if(!busy)action.run();});return v;}
    private EditText field(String hint,int input){EditText value=new EditText(this);value.setHint(hint);value.setTextColor(Ui.INK);value.setHintTextColor(Ui.MUTED);value.setSingleLine(true);value.setInputType(input);value.setBackground(Ui.roundStroke(dp(16),0xDFFFFFFF,dp(1),0x1817202C));value.setBackgroundTintList(null);value.setPadding(dp(16),dp(14),dp(16),dp(14));value.setTextSize(15);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.setMargins(0,dp(5),0,dp(5));body.addView(value,lp);return value;}
    private boolean mine(JSONObject msg){if(msg.has("mine"))return msg.optBoolean("mine");return (!api.session.userId().isEmpty()&&api.session.userId().equals(msg.optString("authorId")))||api.session.sentByMe(msg.optString("id"));}
    private void task(Work work,Done done){
        if(previewMode){notice.setText("預覽不會傳送資料");return;}
        if(busy)return;busy=true;updateReplyControls();notice.setText("處理中…");int origin=generation;
        io.submit(()->{try{JSONObject result=work.run();runOnUiThread(()->{if(isFinishing()||isDestroyed()||origin!=generation)return;busy=false;updateReplyControls();notice.setText("");try{done.accept(result);}catch(Exception e){notice.setText("未能顯示回應，請重新整理");}});}
        catch(Exception e){runOnUiThread(()->{if(isDestroyed()||origin!=generation)return;busy=false;updateReplyControls();notice.setText(e.getMessage()==null?"連線失敗，請重試":e.getMessage());});}});
    }
    void showDrivingMap(){if(!screen.equals("home")||content==null)home();}

    private void home(){
        tabFocus="home";
        page("","home");
        showDrivingView(driving.homeView(this::community));
    }

    void showSpeedScreen(){if(!screen.equals("speed"))speed();}

    private void speed(){
        tabFocus="speed";
        page("","speed");
        showDrivingView(driving.speedView());
    }

    private void showDrivingView(View view){
        attachDrivingView(view);
        refreshDrivingVisibility();
        applyInsets();
    }

    private void attachDrivingView(View view){
        content.removeAllViews();
        if(view.getParent() instanceof ViewGroup parent)parent.removeView(view);
        content.setBackgroundColor(Color.TRANSPARENT);
        content.addView(view,new LinearLayout.LayoutParams(-1,-1));
    }

    private void community(){
        tabFocus="home";
        page(driving.tr("泊車互助","Parking Community"),"community");
        headerAction(R.drawable.ic_tab_chat,driving.tr("提醒對話","Reminder conversations"),()->inbox(true));
        headerAction(R.drawable.ic_tab_settings,driving.tr("車牌與提醒設定","Plates and reminder settings"),this::communitySettings);
        SettingsList list=new SettingsList(driving,body);
        if(communityScanner!=null){
            communityScanner.close();
            if(communityScanner.view().getParent() instanceof ViewGroup parent)parent.removeView(communityScanner.view());
        }
        communityScanner=new CommunityScanner(this,driving,this::checkRecipient,this::requestScannerCamera);
        body.addView(communityScanner.view());

        LinearLayout actions=driving.row();
        actions.setGravity(Gravity.CENTER);
        var actionLayout=new LinearLayout.LayoutParams(-1,-2);
        actionLayout.topMargin=dp(14);
        actionLayout.bottomMargin=dp(12);
        body.addView(actions,actionLayout);
        platePhoto=scannerAction(driving.tr("拍照辨識","Recognize from photo"),R.drawable.ic_camera,this::capturePlatePhoto);
        var photoLayout=new LinearLayout.LayoutParams(-2,dp(46));
        photoLayout.setMarginEnd(dp(8));
        actions.addView(platePhoto,photoLayout);
        actions.addView(scannerAction(driving.tr("手動輸入","Enter manually"),R.drawable.ic_keyboard,()->plateEntry(false)),
            new LinearLayout.LayoutParams(-2,dp(46)));

        list.group();
        list.note(driving.tr("自訂車牌請手動輸入。辨識後仍需確認車牌。",
            "Enter custom plates manually. Confirm the plate after recognition."));
        list.row("使用須知",()->Ui.showDialog(new AlertDialog.Builder(this).setTitle("泊車互助")
            .setMessage("只提供互助提醒，不提供咪錶繳費、代繳或罰單資訊認證。車牌可由多位獲授權駕駛者共同綁定。")
            .setPositiveButton("知道了",null),false));
        refreshDrivingVisibility();
    }

    private Button scannerAction(String title,int icon,Runnable action){
        Button button=driving.control(title,action);
        button.setCompoundDrawablesRelativeWithIntrinsicBounds(Ui.icon(this,icon,driving.dark()?0xffa9c7ff:0xff246aab),null,null,null);
        button.setCompoundDrawablePadding(dp(5));
        button.setTextSize(14);
        return button;
    }

    private void requestScannerCamera(){
        if(!api.session.onboarded()){onboarding();return;}
        if(communityScanner.hasCameraAccess())return;
        requestPermissions(new String[]{Manifest.permission.CAMERA},COMMUNITY_CAMERA);
    }

    private void capturePlatePhoto(){
        if(!communityScanner.hasCameraAccess()||plateCaptureName!=null)return;
        File destination=null;
        try{
            File folder=new File(getCacheDir(),"parking-capture");
            if(!folder.isDirectory()&&!folder.mkdirs())throw new IOException("No capture directory");
            destination=File.createTempFile("plate-",".jpg",folder);
            Uri uri=FileProvider.getUriForFile(this,getPackageName()+".updates",destination);
            Intent capture=new Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT,uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            capture.setClipData(ClipData.newRawUri("Plate photo",uri));
            plateCaptureName=destination.getName();
            startActivityForResult(capture,COMMUNITY_PHOTO);
        }catch(IOException|IllegalArgumentException|ActivityNotFoundException|SecurityException error){
            if(destination!=null)destination.delete();
            plateCaptureName=null;
            notice.setText(driving.tr("未能開啟相機，可手動輸入。","The camera could not open. You can enter a plate manually."));
        }
    }

    private void onboarding(){
        page("先設定自己的車牌？","onboarding");
        text("同一車牌可以多人綁定，共同接收提醒。亦可略過，先幫其他人發提醒。");
        primary("設定車牌",()->{api.session.onboard();plateEntry(true);});
        button("略過，開始掃描",()->{
            api.session.onboard();
            navigateBack();
            requestScannerCamera();
        });
    }
    private void login(){login(this::communitySettings);}
    private void login(Runnable afterLogin){
        page(driving.tr("泊車互助帳號","Parking Community account"),"login");
        SettingsList list=new SettingsList(driving,body,true);
        list.group(driving.tr("電郵登入／註冊","Email sign-in / Register"));
        EditText email=driving.input(driving.tr("電郵地址","Email address"),"",254);
        email.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
        email.setAutofillHints(View.AUTOFILL_HINT_EMAIL_ADDRESS);
        list.field(email);

        EditText code=driving.input(driving.tr("6 位驗證碼","6-digit verification code"),"",6);
        code.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        code.setAutofillHints("smsOTPCode");
        Button verify=driving.control(driving.tr("登入","Sign in"),()->{
            String address=email.getText().toString().trim().toLowerCase(Locale.ROOT);
            String otp=code.getText().toString().trim();
            task(()->api.call("POST","auth/verify",Api.data("email",address,"code",otp),false),result->{
                api.session.save(result.getString("token"));
                api.session.saveIdentity(result.optString("userId"));
                PushService.register(this);
                if(!history.isEmpty())restore(history.peek());
                afterLogin.run();
            });
        });
        Button request=driving.control(driving.tr("取得驗證碼","Get verification code"),()->{
            String address=email.getText().toString().trim().toLowerCase(Locale.ROOT);
            task(()->api.call("POST","auth/start",Api.data("email",address),false),result->{
                if(!address.equals(email.getText().toString().trim().toLowerCase(Locale.ROOT)))return;
                code.setVisibility(View.VISIBLE);
                verify.setVisibility(View.VISIBLE);
                requestOtpFocus(code);
                notice.setText(driving.tr("驗證碼已寄出。10 分鐘內有效，重新寄出要相隔至少 60 秒。",
                    "Code sent. It expires in 10 minutes. Wait at least 60 seconds before resending."));
            });
        });
        list.field(request);
        list.field(code);
        list.field(verify);
        code.setVisibility(View.GONE);
        verify.setVisibility(View.GONE);
        verify.setEnabled(false);
        request.setEnabled(false);
        observeText(email,()->{
            request.setEnabled(email.length()>0);
            code.setText("");
            code.setVisibility(View.GONE);
            verify.setVisibility(View.GONE);
            notice.setText("");
        });
        observeText(code,()->verify.setEnabled(code.getText().toString().matches("[0-9]{6}")));
        list.group();
        list.note(driving.tr("電郵只用於帳號驗證。無需綁定車牌亦可發提醒，請勿分享驗證碼。",
            "Your email is used to verify your account. You can send reminders without linking a plate. Keep the verification code private."));
    }

    private void requestOtpFocus(EditText code){
        code.requestFocus();
        code.post(()->{
            if(code.isShown())new WindowInsetsControllerCompat(getWindow(),code).show(WindowInsetsCompat.Type.ime());
        });
    }

    private static void observeText(EditText input,Runnable changed){
        input.addTextChangedListener(new TextWatcher(){
            @Override public void beforeTextChanged(CharSequence text,int start,int count,int after){}
            @Override public void onTextChanged(CharSequence text,int start,int before,int count){changed.run();}
            @Override public void afterTextChanged(Editable text){}
        });
    }
    private boolean requireLogin(){if(api.session.token().isEmpty()){login(screen.equals("composer")?this::composer:this::communitySettings);return false;}return true;}
    private void settings(){
        tabFocus="settings";
        page(driving.tr("設定","Settings"),"settings");
        driving.homeView(this::community);
        driving.settingsRows(new SettingsList(driving,body));
    }

    void openDrivingSettings(String title,java.util.function.Consumer<SettingsList> rows){
        tabFocus="settings";
        page(title,"drivingSettings");
        rows.accept(new SettingsList(driving,body));
    }

    private void communitySettings(){
        tabFocus="home";
        page(driving.tr("車牌與提醒","Plates and reminders"),"communitySettings");
        boolean signedIn=!api.session.token().isEmpty();
        SettingsList list=new SettingsList(driving,body,true);
        list.group();
        list.row(driving.tr("掃描、確認並提醒司機","Scan, tap and remind the driver"),"",R.drawable.ic_tab_chat,this::finishCommunitySettings);
        list.note(driving.tr("同一車牌可由多位獲授權駕駛者綁定，所有綁定者共用提醒對話。",
            "Multiple authorised drivers can link the same plate and share its reminder conversations."));

        list.group(driving.tr("帳號","Account"));
        if(signedIn){
            list.note(driving.tr("已登入泊車互助","Signed in to Parking Community"));
            list.row(driving.tr("重新驗證登入","Verify sign-in again"),this::login);
            list.destructive(driving.tr("登出","Sign out"),()->task(()->{
                api.call("DELETE","me/devices/"+api.session.deviceId(),null,true);
                return api.call("POST","auth/logout",null,true);
            },r->clearCommunitySession()));
            list.destructive(driving.tr("刪除帳號及資料","Delete account and data"),()->Ui.showDialog(new AlertDialog.Builder(this)
                .setTitle("永久刪除帳號？").setMessage("將刪除車牌綁定、登入及相關訊息，無法復原。")
                .setNegativeButton("取消",null).setPositiveButton("刪除",(d,w)->task(()->api.call("DELETE","me",null,true),
                    r->clearCommunitySession())),true));
        }else list.row(driving.tr("登入／註冊","Sign in or register"),this::login);

        list.group(driving.tr("連線服務","Connection service"));
        EditText server=driving.input(BuildConfig.API_BASE_URL,api.session.baseUrl(),350);
        server.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_VARIATION_URI);
        server.setTextSize(13);
        list.field(server);
        list.row(driving.tr("驗證並儲存網址","Verify and save address"),()->{
            String candidate=server.getText().toString().trim();
            task(()->Api.data("base",api.validateServer(candidate)),r->{
                String value=r.getString("base");
                if(!value.equals(api.session.baseUrl()))clearAccountUi();
                api.session.setBaseUrl(value);
                communitySettings();
                notice.setText("服務驗證成功，已儲存網址。");
            });
        });
        list.note(driving.tr("更換服務後需要重新登入。","Changing the service requires signing in again."));

        LinearLayout bound=driving.column();
        if(signedIn)body.addView(bound);
        list.group(driving.tr("我的車牌（本機草稿）","My plates on this device"));
        for(String draft:api.session.plateDrafts()){
            list.row(draft,signedIn?driving.tr("綁定","Link"):driving.tr("待登入","Sign-in needed"),0,()->{
                if(!signedIn){login(this::communitySettings);return;}
                task(()->api.call("POST","me/plates",Api.data("plate",draft,"authorisedDriver",true),true),
                    r->{api.session.removePlateDraft(draft);communitySettings();});
            });
            list.destructive(driving.tr("刪除草稿 ","Delete draft ")+draft,()->{api.session.removePlateDraft(draft);communitySettings();});
        }
        list.row(driving.tr("新增車牌","Add plate"),()->plateEntry(true));
        list.note(driving.tr("草稿只存在此手機，登入並綁定後先可以接收提醒。",
            "Drafts stay on this device until you sign in and link the plate."));

        list.group(driving.tr("推送通知","Notifications"));
        boolean permission=checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==android.content.pm.PackageManager.PERMISSION_GRANTED;
        list.note(driving.tr("系統權限","System permission")+" · "+(permission?driving.tr("已允許","Allowed"):driving.tr("未允許","Not allowed")));
        if(!BuildConfig.FIREBASE_CONFIGURED)list.note(driving.tr("此版本未設定遠端推送。","Remote push is unavailable in this build."));
        list.row(driving.tr("開啟提醒權限","Allow reminder notifications"),()->{
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},20);
            if(signedIn&&BuildConfig.FIREBASE_CONFIGURED)PushService.register(this);
        });
        list.group(driving.tr("私隱與使用說明","Privacy and use"));
        list.note(driving.tr("對話建立後 7 日自動刪除。禁止騷擾、起底及爭執。平台唔提供咪錶繳費或處理金錢糾紛。",
            "Conversations expire seven days after creation. Do not harass others or disclose personal information. The service does not handle meter payments or disputes."));
        list.row(driving.tr("檢查應用程式更新","Check for updates"),()->updates.check(true));
        if(signedIn)task(()->api.call("GET","me/plates",null,true),r->{
            JSONArray rows=r.getJSONArray("plates");
            if(rows.length()==0)return;
            SettingsList bindings=new SettingsList(driving,bound);
            bindings.group(driving.tr("已綁定車牌","Linked plates"));
            for(int i=0;i<rows.length();i++){
                String number=rows.getJSONObject(i).getString("plate");
                bindings.row(number,driving.tr("已綁定","Linked"),0,()->Ui.showDialog(new AlertDialog.Builder(this)
                    .setTitle("解除 "+number+"？").setMessage("不會影響其他綁定者，你將失去收到的舊對話存取權。")
                    .setNegativeButton("取消",null).setPositiveButton("解除",(d,w)->task(()->api.call("DELETE","me/plates/"+Plate.canonical(number),
                        null,true),v->communitySettings())),true));
            }
        });
    }

    private void clearCommunitySession(){
        api.session.clear();
        clearAccountUi();
        PushService.cancelAll(this);
        home();
    }

    private void plateEntry(boolean own){
        page(own?driving.tr("綁定我的車牌","Link my plate"):driving.tr("輸入對方車牌","Enter the other plate"),"plate");
        scroll.setFillViewport(true);
        StringBuilder value=new StringBuilder();
        List<Button> keys=new ArrayList<>();
        TextView display=driving.label("",32,true);
        display.setTypeface(Typeface.MONOSPACE,Typeface.BOLD);
        display.setGravity(Gravity.CENTER);
        display.setBackground(Ui.round(dp(16),driving.dark()?0xff2c2c2e:0xffe3e4ec));
        body.addView(display,new LinearLayout.LayoutParams(-1,dp(80)));
        TextView rule=driving.label(driving.tr("最多 8 個字元，包括空格。車牌不使用 I、O、Q。",
            "Up to 8 characters including spaces. I, O and Q are unavailable."),13,false);
        rule.setGravity(Gravity.CENTER);
        rule.setPadding(0,dp(10),0,dp(10));
        body.addView(rule);
        Switch consent=new Switch(this);
        consent.setText(driving.tr("我確認是車主或獲授權駕駛者，並同意用此車牌接收提醒。",
            "I am the owner or an authorised driver and agree to receive reminders for this plate."));
        consent.setTextColor(driving.dark()?0xfff5f7fc:Ui.INK);
        consent.setMinHeight(dp(52));
        if(own)body.addView(consent);
        body.addView(new Space(this),new LinearLayout.LayoutParams(1,0,1));

        Button space=driving.control(driving.tr("空格","Space"),()->{});
        Button confirm=driving.control(own?driving.tr("綁定車牌","Link plate"):driving.tr("確認車牌","Confirm plate"),
            ()->confirmPlate(value.toString(),own));
        confirm.setBackground(Ui.ripple(dp(24),driving.dark()?0xff194f8f:0xffc7e1ff));
        Runnable update=()->{
            display.setText(value.isEmpty()?driving.tr("車牌號碼","Number plate"):value.toString());
            display.setContentDescription(driving.tr("車牌 ","Plate ")+value);
            space.setEnabled(!value.isEmpty()&&value.length()<8&&value.charAt(value.length()-1)!=' ');
            for(Button key:keys)key.setEnabled(value.length()<8);
            confirm.setEnabled(Plate.valid(value.toString())&&(!own||consent.isChecked()));
            confirm.setAlpha(confirm.isEnabled()?1:.54f);
        };
        for(String letters:new String[]{"1234567890","ABCDEFGH","JKLMNPRS","TUVWXYZ"}){
            LinearLayout row=driving.row();
            for(char letter:letters.toCharArray()){
                Button key=driving.control(String.valueOf(letter),()->{
                    if(value.length()<8)value.append(letter);
                    update.run();
                });
                key.setTypeface(Typeface.MONOSPACE,Typeface.BOLD);
                key.setMinWidth(0);
                key.setMinimumWidth(0);
                key.setPadding(0,0,0,0);
                key.setBackground(Ui.ripple(dp(11),driving.dark()?0xff333337:0xffe6e7ee));
                var keyLayout=new LinearLayout.LayoutParams(0,dp(47),1);
                keyLayout.setMargins(dp(2),dp(2),dp(2),dp(2));
                row.addView(key,keyLayout);
                keys.add(key);
            }
            body.addView(row);
        }
        LinearLayout tools=driving.row();
        Button clear=driving.control(driving.tr("清除","Clear"),()->{value.setLength(0);update.run();});
        space.setOnClickListener(view->{value.append(' ');update.run();});
        Button delete=driving.control("⌫",driving.tr("刪除上一個字元","Delete last character"),()->{
            if(!value.isEmpty())value.setLength(value.length()-1);
            update.run();
        });
        for(Button key:List.of(clear,space,delete)){
            var layout=new LinearLayout.LayoutParams(0,dp(46),1);
            layout.setMargins(dp(2),dp(5),dp(2),dp(5));
            tools.addView(key,layout);
        }
        body.addView(tools);
        body.addView(confirm,new LinearLayout.LayoutParams(-1,dp(48)));
        consent.setOnCheckedChangeListener((button,checked)->update.run());
        update.run();
    }

    private void confirmPlate(String value,boolean own){
        String entered=value.trim();
        if(!Plate.valid(entered)||busy)return;
        String standard=Plate.standard(entered);
        String target=standard==null?entered:standard;
        if(!own){
            checkRecipient(target);
        }else if(api.session.token().isEmpty()){
            api.session.savePlateDraft(target);
            if(!history.isEmpty()&&history.peek().name.equals("communitySettings"))restore(history.peek());
            communitySettings();
            notice.setText(driving.tr("已儲存本機草稿，登入後可正式綁定。","Draft saved. Sign in to link it."));
        }else{
            task(()->api.call("POST","me/plates",Api.data("plate",target,"authorisedDriver",true),true),r->{
                if(!history.isEmpty()&&history.peek().name.equals("communitySettings"))restore(history.peek());
                communitySettings();
            });
        }
    }
    private void checkRecipient(String target){
        if(api.session.token().isEmpty()){login(()->checkRecipient(target));return;}
        task(()->api.call("POST","plates/lookup",Api.data("plate",target),true),r->{
            if(!r.optBoolean("available")){notice.setText("此車牌目前沒有可接收提醒的用戶。");return;}
            plate=target;sendText="留意入返咪錶";sendKey=UUID.randomUUID().toString();composer();
        });
    }
    private void composer(){
        page("提醒 "+plate,"composer");text("請再次核對車牌；所有綁定者共用同一條對話。");
        for(String t:new String[]{"小心違例泊車","留意入返咪錶","我幫你墊錢入咗咪錶"})button(t,()->{sendText=t;sendKey=UUID.randomUUID().toString();notice.setText("已選："+t);});
        EditText custom=field("自由輸入文字（最多 200 字）",1);custom.setFilters(new InputFilter[]{new InputFilter.LengthFilter(200)});
        text("「我幫你墊錢入咗咪錶」只是發送者的聲明，平台不核實付款，亦不參與咪錶繳費。");
        primary("發送提醒",()->{String message=custom.getText().toString().trim();if(message.isEmpty())message=sendText;sendText=message;if(!requireLogin())return;final String outgoing=message; final String targetPlate=plate;
            String payload=targetPlate+"\n"+outgoing;if(!payload.equals(lastSendPayload)){sendKey=UUID.randomUUID().toString();lastSendPayload=payload;}final String requestKey=sendKey;
            task(()->api.call("POST","threads",Api.data("plate",targetPlate,"text",outgoing,"idempotencyKey",requestKey),true),r->{api.session.markSent(r.optString("messageId"));threadId=r.getString("threadId");api.session.markCreatedThread(threadId);conversation();});});
    }
    private void inbox(){inbox(isCommunityInbox());}
    private boolean isCommunityInbox(){
        return screen.equals("communityInbox")||(!history.isEmpty()&&history.peek().name.equals("communityInbox"));
    }
    private void inbox(boolean community){
        if(api.session.token().isEmpty()){login(()->inbox(community));return;}
        if(community&&screen.equals("login")&&!history.isEmpty()&&history.peek().name.equals("community"))restore(history.peek());
        tabFocus=community?"home":"inbox";
        page(driving.tr("提醒對話","Reminder conversations"),community?"communityInbox":"inbox");
        if(!community)headerAction(R.drawable.ic_refresh,"重新整理對話",this::refreshVisibleConversation);
        task(()->api.call("GET","threads",null,true),this::renderInbox);
    }
    private void renderInbox(JSONObject result)throws Exception{
        String snapshot=result.getJSONArray("threads").toString();if(snapshot.equals(lastInboxJSON))return;lastInboxJSON=snapshot;
        body.removeAllViews();
        JSONArray rows=result.getJSONArray("threads");if(rows.length()==0){section("暫時沒有提醒");muted("收到的提醒會顯示在這裏。");}
        for(int i=0;i<rows.length();i++){
            JSONObject row=rows.getJSONObject(i);JSONObject last=row.optJSONObject("lastMessage");
            String preview=last==null?"提醒對話":(mine(last)?"你：":"對方：")+last.optString("text");
            double when=last!=null?last.optDouble("createdAt",0):row.optDouble("createdAt",0);
            LinearLayout card=new LinearLayout(this);card.setOrientation(LinearLayout.VERTICAL);card.setBackground(Ui.rippleStroke(dp(20),0xDFFFFFFF,dp(1),0x18FFFFFF));card.setPadding(dp(18),dp(17),dp(18),dp(17));Ui.pressFeedback(card);
            LinearLayout top=new LinearLayout(this);top.setOrientation(LinearLayout.HORIZONTAL);top.setGravity(Gravity.CENTER_VERTICAL);
            TextView plateView=new TextView(this);plateView.setText(row.optString("plate"));plateView.setTextSize(17);plateView.setTypeface(null,Typeface.BOLD);plateView.setTextColor(Ui.INK);
            TextView timeView=new TextView(this);timeView.setText(Ui.time(when));timeView.setTextSize(12);timeView.setTextColor(Ui.MUTED);
            top.addView(plateView,new LinearLayout.LayoutParams(0,-2,1));top.addView(timeView);card.addView(top,new LinearLayout.LayoutParams(-1,-2));
            TextView previewView=new TextView(this);previewView.setText(preview);previewView.setTextSize(14);previewView.setTextColor(0xFF55636B);previewView.setSingleLine(true);previewView.setEllipsize(TextUtils.TruncateAt.END);previewView.setPadding(0,dp(4),0,0);
            card.addView(previewView,new LinearLayout.LayoutParams(-1,-2));
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.setMargins(0,0,0,dp(10));body.addView(card,lp);
            card.setOnClickListener(v->{threadId=row.optString("id");plate=row.optString("plate");conversation();});
        }
    }
    private void conversation(){
        if(!previewMode&&api.session.token().isEmpty()){login(this::conversation);return;}page(plate,"conversation");
        headerAction(R.drawable.ic_refresh,"重新整理訊息",this::refreshVisibleConversation);
        messagesPanel=new LinearLayout(this);messagesPanel.setOrientation(LinearLayout.VERTICAL);body.addView(messagesPanel);
        final String targetThread=threadId;
        final ReplyDraft draft=replyDrafts.computeIfAbsent(targetThread,ignored->new ReplyDraft());
        LinearLayout chips=new LinearLayout(this);chips.setOrientation(LinearLayout.HORIZONTAL);
        for(String t:new String[]{"感謝師兄","唔該","多謝提醒"}){
            Button quick=Ui.secondaryButton(this,t);quick.setTextSize(13);quick.setTextColor(Ui.INK);
            quick.setMinHeight(0);quick.setMinimumHeight(0);quick.setMinWidth(0);quick.setMinimumWidth(0);quick.setPadding(dp(10),0,dp(10),0);
            LinearLayout.LayoutParams quickLp=new LinearLayout.LayoutParams(0,dp(40),1);quickLp.setMargins(0,0,dp(8),0);chips.addView(quick,quickLp);replyTemplates.add(quick);
            quick.setOnClickListener(v->{replyInput.setText(t);replyInput.setSelection(replyInput.length());notice.setText("");});
        }
        footer.addView(chips,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout replyBar=new LinearLayout(this);replyBar.setOrientation(LinearLayout.HORIZONTAL);replyBar.setGravity(Gravity.CENTER_VERTICAL);
        replyInput=new EditText(this);replyInput.setHint("輸入回覆，或揀上面快捷句");replyInput.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE);replyInput.setMaxLines(3);replyInput.setFilters(new InputFilter[]{new InputFilter.LengthFilter(200)});
        replyInput.setTextColor(Ui.INK);replyInput.setHintTextColor(Ui.MUTED);replyInput.setBackgroundTintList(null);
        replyInput.setBackground(Ui.roundStroke(dp(24),0xEFFFFFFF,dp(1),0x1817202C));replyInput.setPadding(dp(18),dp(12),dp(18),dp(12));replyInput.setTextSize(15);
        replyBar.addView(replyInput,new LinearLayout.LayoutParams(0,-2,1));
        replySend=new Button(this);replySend.setText("↑");replySend.setAllCaps(false);replySend.setContentDescription("發送回覆");replySend.setTextSize(21);replySend.setTypeface(null,Typeface.BOLD);replySend.setTextColor(Color.WHITE);
        replySend.setBackground(Ui.ripple(dp(24),Ui.ACCENT));replySend.setMinHeight(0);replySend.setMinimumHeight(0);replySend.setMinWidth(0);replySend.setMinimumWidth(0);replySend.setPadding(0,0,0,0);
        replySend.setBackgroundTintList(null);Ui.pressFeedback(replySend);
        LinearLayout.LayoutParams sendLp=new LinearLayout.LayoutParams(dp(48),dp(48));sendLp.setMargins(dp(10),0,0,0);replyBar.addView(replySend,sendLp);
        LinearLayout.LayoutParams barLp=new LinearLayout.LayoutParams(-1,-2);barLp.topMargin=dp(10);footer.addView(replyBar,barLp);
        replyInput.setText(draft.text);
        replyInput.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence t,int start,int count,int after){}public void onTextChanged(CharSequence t,int start,int before,int count){draft.text=t.toString();updateReplyControls();}public void afterTextChanged(Editable t){}});
        replySend.setOnClickListener(v->{String value=replyInput.getText().toString().trim();if(busy||value.isEmpty())return;
            final String key=draft.beginAttempt(value);
            task(()->api.call("POST","threads/"+targetThread+"/messages",Api.data("text",value,"idempotencyKey",key),true),r->{api.session.markSent(r.optString("id"));draft.sent();replyInput.setText("");notice.setText("回覆已發送");refreshVisibleConversation();});});
        headerAction(R.drawable.ic_info,"舉報對話",()->Ui.showDialog(new AlertDialog.Builder(this).setTitle("舉報此對話？")
            .setNegativeButton("取消",null).setPositiveButton("舉報",(d,w)->task(()->api.call("POST","threads/"+targetThread+"/reports",Api.data("reason","用戶舉報不當訊息"),true),r->notice.setText("舉報已記錄，等待處理"))),true));
        updateReplyControls();if(!previewMode)task(()->api.call("GET","threads/"+targetThread+"/messages",null,true),this::renderMessages);
    }
    private void updateReplyControls(){
        if(replySend==null||replyInput==null)return;
        boolean canSend=!busy&&!replyInput.getText().toString().trim().isEmpty();replySend.setEnabled(canSend);replySend.setAlpha(canSend?1:.4f);replySend.setText(busy?"…":"↑");
        replyInput.setEnabled(!busy);for(Button quick:replyTemplates)quick.setEnabled(!busy);
    }
    private void renderMessages(JSONObject result)throws Exception{
        if(messagesPanel==null)return;String snapshot=result.getJSONArray("messages").toString();if(snapshot.equals(lastThreadJSON))return;lastThreadJSON=snapshot;
        boolean atBottom=scroll==null||scroll.getChildAt(0).getHeight()-scroll.getHeight()-scroll.getScrollY()<dp(100);
        boolean first=currentMessages.length()==0;
        currentMessages=result.getJSONArray("messages");messagesPanel.removeAllViews();
        if(currentMessages.length()>0)api.session.inferFirstAuthor(threadId,currentMessages.getJSONObject(0).optString("authorId"));
        if(currentMessages.length()==0)muted("暫時沒有訊息");
        for(int i=0;i<currentMessages.length();i++){
            JSONObject msg=currentMessages.getJSONObject(i);boolean mine=mine(msg);
            FrameLayout row=new FrameLayout(this);row.setPadding(0,dp(5),0,dp(5));
            LinearLayout bubble=new LinearLayout(this);bubble.setOrientation(LinearLayout.VERTICAL);
            bubble.setBackground(Ui.bubble(dp(19),mine?Ui.MINE:Ui.CARD,mine));bubble.setPadding(dp(14),dp(9),dp(14),dp(9));
            TextView bodyText=new TextView(this);bodyText.setText(msg.optString("text"));bodyText.setTextSize(16);bodyText.setTextColor(mine?Ui.MINE_INK:Ui.INK);
            bodyText.setMaxWidth(Math.min(dp(300),Math.max(dp(100),(int)(getResources().getDisplayMetrics().widthPixels*.76f)-dp(68))));bodyText.setLineSpacing(dp(2),1);
            TextView time=new TextView(this);time.setText(Ui.time(msg.optDouble("createdAt",0)));time.setTextSize(10);time.setTextColor(mine?0xCEFFFFFF:Ui.MUTED);time.setPadding(0,dp(5),0,0);
            bubble.addView(bodyText,new LinearLayout.LayoutParams(-2,-2));LinearLayout.LayoutParams timeLp=new LinearLayout.LayoutParams(-2,-2);timeLp.gravity=Gravity.END;bubble.addView(time,timeLp);
            bubble.setContentDescription((mine?"你：":"對方：")+msg.optString("text"));bubble.setTag(mine?"message.outgoing":"message.incoming");
            row.addView(bubble,new FrameLayout.LayoutParams(-2,-2,mine?Gravity.END:Gravity.START));messagesPanel.addView(row,new LinearLayout.LayoutParams(-1,-2));
            if(!mine)bubble.setOnLongClickListener(w->{Ui.showDialog(new AlertDialog.Builder(this).setTitle("封鎖此發送者？").setMessage("之後不會再互相接收提醒。").setNegativeButton("取消",null).setPositiveButton("封鎖",(d,n)->task(()->api.call("POST","blocks",Api.data("userId",msg.optString("authorId")),true),r->inbox())),true);return true;});
        }
        if(scroll!=null&&(atBottom||first))scroll.post(()->scroll.fullScroll(View.FOCUS_DOWN));
    }

    void previewInboxForTesting(JSONObject fixture) throws Exception {
        if(!BuildConfig.DEBUG)throw new IllegalStateException("Debug UI fixture only");
        previewMode=true;tabFocus="inbox";page("提醒對話","inbox");renderInbox(fixture);
    }

    void previewMessagesForTesting(JSONObject fixture) throws Exception {
        if(!BuildConfig.DEBUG||!previewMode)throw new IllegalStateException("Debug UI fixture only");
        renderMessages(fixture);
    }
    private void refreshVisibleConversation(){
        if(previewMode||!resumed||busy||polling||api.session.token().isEmpty()||(!screen.equals("conversation")&&!screen.equals("inbox")&&!screen.equals("communityInbox")))return;
        polling=true;int origin=generation;boolean isThread=screen.equals("conversation");String path=isThread?"threads/"+threadId+"/messages":"threads";
        io.submit(()->{try{JSONObject result=api.call("GET",path,null,true);runOnUiThread(()->{polling=false;if(isFinishing()||isDestroyed()||!resumed||origin!=generation)return;try{if(isThread)renderMessages(result);else renderInbox(result);}catch(Exception e){notice.setText("未能更新對話，請稍後重試");}});}
            catch(Exception e){runOnUiThread(()->{polling=false;if(resumed&&origin==generation)notice.setText("自動更新暫未完成；可手動重試。回覆草稿已保留。");});}});
    }
    @Override protected void onSaveInstanceState(@NonNull Bundle state){
        if(screen.equals("home")||screen.equals("speed")||screen.equals("settings"))state.putString("rootDrivingTab",screen);
        if(screen.equals("community")){
            state.putBoolean("communityScannerOpen",true);
            state.putString("plateCaptureName",plateCaptureName);
        }
        driving.saveInstanceState(state);super.onSaveInstanceState(state);
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(request==COMMUNITY_PHOTO){
            String name=plateCaptureName;
            plateCaptureName=null;
            if(name==null)return;
            File file=new File(getCacheDir(),"parking-capture/"+name);
            if(result==RESULT_OK&&screen.equals("community")&&communityScanner!=null){
                communityScanner.readPhoto(FileProvider.getUriForFile(this,getPackageName()+".updates",file),file::delete);
            }else file.delete();
        }else driving.result(request,result,data);
    }
    @Override public void onRequestPermissionsResult(int request,String[] permissions,int[] grants){
        super.onRequestPermissionsResult(request,permissions,grants);
        if(request==20){PushService.register(this);if(screen.equals("communitySettings"))communitySettings();}
        else if(request==COMMUNITY_CAMERA){
            refreshDrivingVisibility();
            if(screen.equals("community")&&grants.length>0&&grants[0]!=android.content.pm.PackageManager.PERMISSION_GRANTED
                    &&!shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)){
                startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package",getPackageName(),null)));
            }
        }
        else driving.permission(request);
    }
    @Override protected void onStart(){super.onStart();windowTracker.addWindowLayoutInfoListener(this,getMainExecutor(),windowListener);}
    @Override protected void onStop(){windowTracker.removeWindowLayoutInfoListener(windowListener);super.onStop();}
    @Override protected void onResume(){super.onResume();resumed=true;refreshDrivingVisibility();driving.replayHostVisible(true);driving.resume();live.removeCallbacks(poll);live.postDelayed(poll,5000);if(api!=null)PushService.register(this);if(updates!=null)updates.resumed();}
    @Override protected void onPause(){resumed=false;refreshDrivingVisibility();driving.replayHostVisible(false);if(orbs!=null)orbs.stop();live.removeCallbacks(poll);super.onPause();}
    @Override public void onLowMemory(){super.onLowMemory();driving.lowMemory();}
    @Override protected void onDestroy(){if(communityScanner!=null)communityScanner.close();driving.close();if(orbs!=null)orbs.stop();if(updates!=null)updates.close();live.removeCallbacks(poll);io.shutdown();super.onDestroy();}
}
