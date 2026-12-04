/*
 * Decompiled with CFR 0.152.
 */
package com.group_finity.mascot.config;

import com.group_finity.mascot.Mascot;
import com.group_finity.mascot.Tr;
import com.group_finity.mascot.action.Action;
import com.group_finity.mascot.behavior.Behavior;
import com.group_finity.mascot.config.ActionBuilder;
import com.group_finity.mascot.config.BehaviorBuilder;
import com.group_finity.mascot.config.Entry;
import com.group_finity.mascot.config.PoseLoader;
import com.group_finity.mascot.environment.Area;
import com.group_finity.mascot.exception.ActionInstantiationException;
import com.group_finity.mascot.exception.BehaviorInstantiationException;
import com.group_finity.mascot.exception.ConfigurationException;
import com.group_finity.mascot.exception.VariableException;
import com.group_finity.mascot.script.VariableMap;
import java.awt.Point;
import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.ResourceBundle;
import java.util.Set;
import java.util.logging.Level;
import java.util.logging.Logger;

public class Configuration {
    private static final Logger log = Logger.getLogger(Configuration.class.getName());
    private Schema schema = Schema.EN;
    private final Map<String, String> constants = new LinkedHashMap<String, String>(2);
    private final Map<String, ActionBuilder> actionBuilders = new LinkedHashMap<String, ActionBuilder>();
    private final Map<String, BehaviorBuilder> behaviorBuilders = new LinkedHashMap<String, BehaviorBuilder>();

    public void load(PoseLoader poseLoader, Entry ... mascotNodes) throws ConfigurationException, IOException {
        for (Entry mascotNode : mascotNodes) {
            this.load(poseLoader, mascotNode);
        }
    }

    public void load(PoseLoader poseLoader, Entry mascotNode) throws IOException, ConfigurationException {
        for (Schema lang : Schema.values()) {
            if (!mascotNode.hasChild(lang.tr("ActionList")) && !mascotNode.hasChild(lang.tr("BehaviourList"))) continue;
            this.schema = lang;
            break;
        }
        for (Entry constant : mascotNode.selectChildren(this.getSchema().getString("Constant"))) {
            String name = constant.getAttribute(this.getSchema().getString("Name"));
            String value = constant.getAttribute(this.getSchema().getString("Value"));
            this.getConstants().put(name, value);
        }
        for (Entry actionListNode : mascotNode.selectChildren(this.getSchema().getString("ActionList"))) {
            for (Entry actionNode : actionListNode.selectChildren(this.getSchema().getString("Action"))) {
                ActionBuilder action = new ActionBuilder(this, actionNode, poseLoader);
                if (this.getActionBuilders().containsKey(action.getName())) {
                    throw new ConfigurationException(Tr.tr("DuplicateActionErrorMessage") + ": " + action.getName());
                }
                this.getActionBuilders().put(action.getName(), action);
            }
        }
        for (Entry behaviourListNode : mascotNode.selectChildren(this.getSchema().getString("BehaviourList"))) {
            this.loadBehaviors(behaviourListNode, new ArrayList<String>());
        }
    }

    private void loadBehaviors(Entry behaviourListNode, List<String> conditions) {
        for (Entry node : behaviourListNode.getChildren()) {
            if (node.getName().equals(this.getSchema().getString("Condition"))) {
                ArrayList<String> newConditions = new ArrayList<String>(conditions);
                newConditions.add(node.getAttribute(this.getSchema().getString("Condition")));
                this.loadBehaviors(node, newConditions);
                continue;
            }
            if (!node.getName().equals(this.getSchema().getString("Behaviour"))) continue;
            BehaviorBuilder behavior = new BehaviorBuilder(this, node, conditions);
            this.getBehaviorBuilders().put(behavior.getName(), behavior);
        }
    }

    public Action buildAction(String name, Map<String, String> params) throws ActionInstantiationException {
        ActionBuilder factory = this.getActionBuilders().get(name);
        if (factory == null) {
            throw new ActionInstantiationException(Tr.tr("NoCorrespondingActionFoundErrorMessage") + ": " + name);
        }
        return factory.buildAction(params);
    }

    public void validate() throws ConfigurationException {
        for (ActionBuilder actionBuilder : this.getActionBuilders().values()) {
            actionBuilder.validate();
        }
        for (BehaviorBuilder behaviorBuilder : this.getBehaviorBuilders().values()) {
            behaviorBuilder.validate();
        }
    }

    public Behavior buildBehavior(String previousName, Mascot mascot) throws BehaviorInstantiationException {
        // 修改点：任何“首次生成”（previousName == null）都固定从屏幕水平中央的上方落下，
        // 避免引擎默认的 (-4000,-4000) 出生点导致角色从屏幕左侧边缘走进画面
        if (previousName == null) {
            // 启动初期引擎的 Screen Area 可能还是 0..0，优先用 AWT 的屏幕范围
            java.awt.Rectangle bounds = java.awt.GraphicsEnvironment.getLocalGraphicsEnvironment()
                .getDefaultScreenDevice().getDefaultConfiguration().getBounds();
            int left = bounds.x;
            int width = bounds.width;
            int top = bounds.y;
            if (width <= 0) {
                Area screen = mascot.getEnvironment().getScreen();
                left = screen.getLeft();
                width = screen.getWidth();
                top = screen.getTop();
            }
            mascot.setAnchor(new Point(left + width / 2, top - (mascot.getBounds().height + 128)));
            return this.buildBehavior(this.getSchema().getString("Fall"));
        }
        VariableMap context = new VariableMap();
        context.putAll(this.getConstants());
        context.put("mascot", (Object)mascot);
        ArrayList<BehaviorBuilder> candidates = new ArrayList<BehaviorBuilder>();
        long totalFrequency = 0L;
        for (BehaviorBuilder behaviorBuilder : this.getBehaviorBuilders().values()) {
            try {
                if (!behaviorBuilder.isEffective(context)) continue;
                candidates.add(behaviorBuilder);
                totalFrequency += (long)behaviorBuilder.getFrequency();
            }
            catch (VariableException e) {
                log.log(Level.WARNING, "An error occurred calculating the frequency of the action", e);
            }
        }
        if (previousName != null) {
            BehaviorBuilder previousBehaviorFactory = this.getBehaviorBuilders().get(previousName);
            if (!previousBehaviorFactory.isNextAdditive()) {
                totalFrequency = 0L;
                candidates.clear();
            }
            for (BehaviorBuilder behaviorFactory : previousBehaviorFactory.getNextBehaviorBuilders()) {
                try {
                    if (!behaviorFactory.isEffective(context)) continue;
                    candidates.add(behaviorFactory);
                    totalFrequency += (long)behaviorFactory.getFrequency();
                }
                catch (VariableException e) {
                    log.log(Level.WARNING, "An error occurred calculating the frequency of the behavior", e);
                }
            }
        }
        if (totalFrequency == 0L) {
            Area s = mascot.getEnvironment().getScreen();
            // 修改点：新角色统一从屏幕水平中央、屏幕上方外侧出现，随后 Fall 行为落下
            int spawnX = s.getLeft() + s.getWidth() / 2;
            int spawnY = s.getTop() - (mascot.getBounds().height + 128);
            mascot.setAnchor(new Point(spawnX, spawnY));
            return this.buildBehavior(this.getSchema().getString("Fall"));
        }
        double random = Math.random() * (double)totalFrequency;
        for (BehaviorBuilder behaviorFactory : candidates) {
            if (!((random -= (double)behaviorFactory.getFrequency()) < 0.0)) continue;
            return behaviorFactory.buildBehavior();
        }
        return null;
    }

    public Behavior buildBehavior(String name) throws BehaviorInstantiationException {
        if (this.getBehaviorBuilders().containsKey(name)) {
            return this.getBehaviorBuilders().get(name).buildBehavior();
        }
        throw new BehaviorInstantiationException(Tr.tr("NoBehaviourFoundErrorMessage") + ": Behaviour=" + name);
    }

    private Map<String, String> getConstants() {
        return this.constants;
    }

    Map<String, ActionBuilder> getActionBuilders() {
        return this.actionBuilders;
    }

    private Map<String, BehaviorBuilder> getBehaviorBuilders() {
        return this.behaviorBuilders;
    }

    public Set<String> getBehaviorNames() {
        return this.behaviorBuilders.keySet();
    }

    public ResourceBundle getSchema() {
        return this.schema.getRb();
    }

    public static enum Schema {
        JP(Locale.JAPANESE),
        EN(Locale.ENGLISH);

        private final ResourceBundle resourceBundle;

        private Schema(Locale locale) {
            this.resourceBundle = ResourceBundle.getBundle("schema", locale);
        }

        public ResourceBundle getRb() {
            return this.resourceBundle;
        }

        public String tr(String s) {
            return this.getRb().getString(s);
        }
    }
}

