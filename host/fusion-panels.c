/* Wine shapes Fusion's ARGB Browser and Comments overlays to their visible
 * pixels. XWayland can leave the rest black. Keep the shape for hit testing
 * and let per-pixel alpha determine what gets painted. */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/shape.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

static int window_error(Display *display, XErrorEvent *error)
{
    /* A transient can disappear between a MapNotify and the property reads. */
    if (error->error_code != BadWindow && error->error_code != BadDrawable) {
        char message[128];
        XGetErrorText(display, error->error_code, message, sizeof message);
        fprintf(stderr, "fusion-panels: %s (request %d)\n", message, error->request_code);
    }
    return 0;
}

static bool fusion_window(Display *display, Window window)
{
    XClassHint hint = {0};
    if (!XGetClassHint(display, window, &hint))
        return false;
    bool match = hint.res_class && strcmp(hint.res_class, "fusion360.exe") == 0;
    XFree(hint.res_name);
    XFree(hint.res_class);
    return match;
}

static void fix_shape(Display *display, Window window)
{
    Bool shaped, clip;
    int x, y;
    unsigned int width, height;
    if (!XShapeQueryExtents(display, window, &shaped, &x, &y, &width, &height,
                            &clip, &x, &y, &width, &height) || !shaped)
        return;
    XShapeCombineShape(display, window, ShapeInput, 0, 0, window, ShapeBounding, ShapeSet);
    XShapeCombineMask(display, window, ShapeBounding, 0, 0, None, ShapeSet);
}

static void watch_panel(Display *display, Window window)
{
    Window owner;
    XWindowAttributes attrs;
    if (!XGetTransientForHint(display, window, &owner) || !owner ||
        !fusion_window(display, window) || !fusion_window(display, owner) ||
        !XGetWindowAttributes(display, window, &attrs) || attrs.depth != 32)
        return;
    char *name = NULL;
    if (!XFetchName(display, window, &name))
        return;
    if (name && strcmp(name, "Fusion360") == 0) {
        XShapeSelectInput(display, window, ShapeNotifyMask);
        fix_shape(display, window);
    }
    XFree(name);
}

int main(void)
{
    Display *display = XOpenDisplay(NULL);
    int base, error, major, minor;
    if (!display || !XShapeQueryExtension(display, &base, &error) ||
        !XShapeQueryVersion(display, &major, &minor) || (major == 1 && minor < 1)) {
        fputs("fusion-panels: X display with SHAPE 1.1 required\n", stderr);
        return 1;
    }
    XSetErrorHandler(window_error);
    Window root = DefaultRootWindow(display), parent, *children;
    unsigned int count;
    XSelectInput(display, root, SubstructureNotifyMask);
    if (XQueryTree(display, root, &root, &parent, &children, &count)) {
        for (unsigned int i = 0; i < count; ++i)
            watch_panel(display, children[i]);
        XFree(children);
    }
    for (;;) {
        XEvent event;
        XNextEvent(display, &event);
        if (event.type == MapNotify) {
            watch_panel(display, event.xmap.window);
        } else if (event.type == base + ShapeNotify) {
            XShapeEvent *shape = (XShapeEvent *)&event;
            /* Ignore our own input changes and bounding resets. */
            if (shape->kind == ShapeBounding && shape->shaped)
                fix_shape(display, shape->window);
        }
    }
}
