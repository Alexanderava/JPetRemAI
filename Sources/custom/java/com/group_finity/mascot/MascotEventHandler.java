/*
 * MascotEventHandler(PatchMascotEventHandler 重建)
 * 来源:CFR 反编译 v6.2.38 jar 内同名类,功能一致 +
 * 新增:右键菜单「關閉」上方插入「設定」→ POST 127.0.0.1:17523 open_ai_settings → App 打开 AI 對話設定
 */
package com.group_finity.mascot;

import com.group_finity.mascot.Main;
import com.group_finity.mascot.Mascot;
import com.group_finity.mascot.NativeFactory;
import com.group_finity.mascot.Tr;
import com.group_finity.mascot.behavior.Behavior;
import com.group_finity.mascot.config.Configuration;
import com.group_finity.mascot.exception.CantBeAliveException;
import com.group_finity.mascot.plugin.I18nV5;
import com.group_finity.mascot.ui.contextmenu.MenuItemRep;
import com.group_finity.mascot.ui.contextmenu.MenuRep;
import com.group_finity.mascot.ui.contextmenu.TopLevelMenuRep;
import com.group_finity.mascot.window.TranslucentWindowEvent;
import com.group_finity.mascot.window.TranslucentWindowEventHandler;
import java.util.ArrayList;

class MascotEventHandler
implements TranslucentWindowEventHandler {
    private final Mascot mascot;

    public MascotEventHandler(Mascot mascot) {
        this.mascot = mascot;
    }

    @Override
    public void onDragBegin(TranslucentWindowEvent event) {
        if (this.mascot.getBehavior() != null) {
            try {
                this.mascot.getBehavior().mousePressed(event);
            }
            catch (CantBeAliveException e) {
                Main.showError(Tr.tr("SevereShimejiErrorErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                this.mascot.dispose();
            }
        }
    }

    @Override
    public void onDragEnd(TranslucentWindowEvent event) {
        if (this.mascot.getBehavior() != null) {
            try {
                this.mascot.getBehavior().mouseReleased(event);
            }
            catch (CantBeAliveException e) {
                Main.showError(Tr.tr("SevereShimejiErrorErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                this.mascot.dispose();
            }
        }
    }

    /** 通知 App 打開 AI 對話設定:URL Scheme 直喚(不依賴 17523/AgentBridge 開關) */
    private void openAISettings() {
        try {
            java.awt.Desktop.getDesktop().browse(new java.net.URI("jpetrem://ai-settings"));
        }
        catch (Exception e) {
            System.out.println("[Patch] open_ai_settings failed: " + e.getMessage());
        }
    }

    @Override
    public TopLevelMenuRep getContextMenuRep() {
        MenuItemRep[] items = new MenuItemRep[12];
        String setName = I18nV5.t("char_" + this.mascot.getImageSet().toLowerCase(), this.mascot.getImageSet());
        String callAnother = Tr.tr("CallAnother");
        if (!callAnother.contains(setName)) {
            callAnother = callAnother + " " + setName;
        }
        items[0] = new MenuItemRep(callAnother, () -> Main.getInstance().createMascot(this.mascot.getImageSet()));
        items[1] = MenuItemRep.SEPARATOR;
        items[2] = new MenuItemRep(Tr.tr("FollowCursor"), () -> {
            Configuration configuration = Main.getInstance().getConfiguration(this.mascot.getImageSet());
            this.mascot.getManager().setBehaviorAll(configuration, "ChaseMouse", this.mascot.getImageSet());
        });
        items[3] = new MenuItemRep(Tr.tr("RestoreWindows"), () -> NativeFactory.getInstance().getEnvironment().restoreIE());
        items[4] = new MenuItemRep(Tr.tr("RevealStatistics"), () -> this.mascot.startDebugUi());
        items[5] = MenuItemRep.SEPARATOR;
        items[6] = this.createBehaviourSubmenu(Tr.tr("SetBehaviour"));
        items[7] = MenuItemRep.SEPARATOR;
        // AI 設定入口已移至 App 設定頁(快捷鍵下方「AI设置」),右鍵選單不再加入
        items[8] = new MenuItemRep(Tr.tr("Dismiss"), () -> this.mascot.dispose());
        items[9] = new MenuItemRep(Tr.tr("DismissOthers"), () -> this.mascot.getManager().remainOne(this.mascot.getImageSet()));
        items[10] = new MenuItemRep(Tr.tr("DismissAllOthers"), () -> this.mascot.getManager().remainOne(this.mascot));
        items[11] = new MenuItemRep(Tr.tr("DismissAll"), () -> System.exit(0));
        TopLevelMenuRep menu = new TopLevelMenuRep("Shimeji Popup", items);
        menu.setOnOpenAction(() -> this.mascot.setAnimating(false));
        menu.setOnCloseAction(() -> this.mascot.setAnimating(true));
        return menu;
    }

    private MenuRep createBehaviourSubmenu(String title) {
        Configuration configuration = Main.getInstance().getConfiguration(this.mascot.getImageSet());
        boolean translate = Main.getInstance().shouldTranslateBehaviorNames();
        ArrayList<MenuItemRep> list = new ArrayList<MenuItemRep>();
        for (String name : configuration.getBehaviorNames()) {
            String label = translate ? Tr.trBv(name) : name;
            try {
                Behavior behavior = configuration.buildBehavior(name);
                if (behavior.isHidden()) continue;
                list.add(new MenuItemRep(label, () -> {
                    try {
                        this.mascot.setBehavior(configuration.buildBehavior(name));
                    }
                    catch (Exception e) {
                        Main.showError(Tr.tr("CouldNotSetBehaviourErrorMessage") + "\n" + e.getMessage() + "\n" + Tr.tr("SeeLogForDetails"));
                    }
                }));
            }
            catch (Exception e) {}
        }
        return new MenuRep(title, list.toArray(new MenuItemRep[0]));
    }
}
