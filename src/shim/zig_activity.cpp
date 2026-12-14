// zig_activity.cpp: registers a Zig-provided LabActivity with MeshulaLab's
// Orchestrator as a real C++ MeshulaLab::Activity subclass.
//
// Why: the C registration path (lab_orchestrator_register_activity) keeps the
// caller's `instance` pointer, and the orchestrator then treats any non-null
// `instance` that is not the host Activity as a C++ Activity subclass: it
// writes active/uiVisible/windowMode into it before each RunUI and calls its
// virtual _activate()/_deactivate() when the C callbacks are null
// (StudioCore.cpp _syncPluginActivityState, StudioCore.hpp Activate). A Zig
// object cannot survive that. Here `instance` is the ZigActivity itself, so
// the orchestrator's assumptions hold, and every callback is forwarded to the
// Zig table with the Zig context pointer.
//
// This bypasses the stable C API and depends on MeshulaLab's C++ ABI
// (std::function, std::shared_ptr), which is fine while both are built from
// source with one compiler. Revisit (todo ml-instance-sync, sz-shim-revisit).

#include "OrchestratorC.h"
#include "Orchestrator.hpp"

#include <memory>
#include <string>

namespace {

class ZigActivity : public MeshulaLab::Activity {
public:
    explicit ZigActivity(const LabActivity& table)
        : MeshulaLab::Activity(stripped(table)), zig_(table)
    {
        // Forward only the callbacks Zig provided; the orchestrator skips
        // null ones.
        if (zig_.Activate)         activity.Activate = &ZigActivity::activate;
        if (zig_.Deactivate)       activity.Deactivate = &ZigActivity::deactivate;
        if (zig_.Update)           activity.Update = &ZigActivity::update;
        if (zig_.Render)           activity.Render = &ZigActivity::render;
        if (zig_.PreRunUI)         activity.PreRunUI = &ZigActivity::pre_run_ui;
        if (zig_.RunUI)            activity.RunUI = &ZigActivity::run_ui;
        if (zig_.Menu)             activity.Menu = &ZigActivity::menu;
        if (zig_.ToolBar)          activity.ToolBar = &ZigActivity::tool_bar;
        if (zig_.ViewportHoverBid) activity.ViewportHoverBid = &ZigActivity::hover_bid;
        if (zig_.ViewportHovering) activity.ViewportHovering = &ZigActivity::hovering;
        if (zig_.ViewportDragBid)  activity.ViewportDragBid = &ZigActivity::drag_bid;
        if (zig_.ViewportDragging) activity.ViewportDragging = &ZigActivity::dragging;
        if (zig_.SetImPlotContext) activity.SetImPlotContext = &ZigActivity::set_implot;
        if (zig_.Documentation)    activity.Documentation = &ZigActivity::documentation;
    }

    void* zig_context() const { return zig_.instance; }

private:
    // The base constructor keeps a non-null instance, so clear it: the
    // Activity then points `instance` at itself.
    static LabActivity stripped(const LabActivity& t) {
        LabActivity copy = t;
        copy.instance = nullptr;
        return copy;
    }

    static ZigActivity* self(void* p) { return static_cast<ZigActivity*>(p); }

    static void activate(void* p) {
        auto* a = self(p);
        a->zig_.Activate(a->zig_.instance);
    }
    static void deactivate(void* p) {
        auto* a = self(p);
        a->zig_.Deactivate(a->zig_.instance);
    }
    static void update(void* p, float dt) {
        auto* a = self(p);
        a->zig_.Update(a->zig_.instance, dt);
    }
    static void render(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        a->zig_.Render(a->zig_.instance, vi);
    }
    static void pre_run_ui(void* p) {
        auto* a = self(p);
        a->zig_.PreRunUI(a->zig_.instance);
    }
    static void run_ui(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        a->zig_.RunUI(a->zig_.instance, vi);
    }
    static void menu(void* p) {
        auto* a = self(p);
        a->zig_.Menu(a->zig_.instance);
    }
    static void tool_bar(void* p) {
        auto* a = self(p);
        a->zig_.ToolBar(a->zig_.instance);
    }
    static int hover_bid(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        return a->zig_.ViewportHoverBid(a->zig_.instance, vi);
    }
    static void hovering(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        a->zig_.ViewportHovering(a->zig_.instance, vi);
    }
    static int drag_bid(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        return a->zig_.ViewportDragBid(a->zig_.instance, vi);
    }
    static void dragging(void* p, const LabViewInteraction* vi) {
        auto* a = self(p);
        a->zig_.ViewportDragging(a->zig_.instance, vi);
    }
    static void set_implot(void* p, void* ctx) {
        auto* a = self(p);
        a->zig_.SetImPlotContext(a->zig_.instance, ctx);
    }
    static const char* documentation(void* p) {
        auto* a = self(p);
        return a->zig_.Documentation(a->zig_.instance);
    }

    LabActivity zig_; // the Zig callback table; zig_.instance is the Zig context
};

} // namespace

extern "C" bool studiola_register_zig_activity(
    LabOrchestrator* orch,
    const LabActivity* table)
{
    if (!orch || !table || !table->name) return false;
    auto* o = reinterpret_cast<MeshulaLab::Orchestrator*>(orch);

    // Copied by value: the caller's struct need not outlive this call. Only
    // the Zig context (table->instance) must stay valid until the
    // orchestrator is destroyed.
    LabActivity copy = *table;
    std::string name = table->name;
    copy.name = nullptr;

    o->RegisterActivity(
        name,
        [copy, name]() -> std::shared_ptr<MeshulaLab::Activity> {
            LabActivity t = copy;
            t.name = name.c_str();
            return std::make_shared<ZigActivity>(t);
        });
    return true;
}

// Plugin path. A plugin's CreateActivity must return a LabActivity whose
// `instance` is a C++ Activity (LabApp casts it, see App.cpp). The returned
// pointer is the C table inside the ZigActivity, so `instance` is the
// ZigActivity itself.

extern "C" LabActivity* studiola_make_zig_activity(const LabActivity* table)
{
    if (!table || !table->name) return nullptr;
    auto* a = new ZigActivity(*table);
    return &a->activity;
}

// Deletes the object made by studiola_make_zig_activity and returns the Zig
// context it was forwarding to (the `instance` of the table it was made from).
extern "C" void* studiola_destroy_zig_activity(LabActivity* activity)
{
    if (!activity || !activity->instance) return nullptr;
    auto* a = static_cast<ZigActivity*>(activity->instance);
    void* context = a->zig_context();
    delete a;
    return context;
}
