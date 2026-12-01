#ifndef AXS_HG999_LIVE_PREVIEW_GEOMETRY_H
#define AXS_HG999_LIVE_PREVIEW_GEOMETRY_H

#include <math.h>
#include <stdbool.h>
#include <stddef.h>

typedef struct { double x, y, width, height; } AxsHG999LiveRect;
typedef struct { double x, y; } AxsHG999LivePoint;
typedef struct { double a, b, c, d, tx, ty; } AxsHG999LiveAffine;

typedef struct {
    bool featureEnabled;
    bool confirmedStatusAndBottomContainer;
    bool confirmedInteractiveControl;
    bool rendererSeparate;
    bool sameWindow;
    bool visibleRootTabBar;
    bool selectedPreview;
    bool stablePresentation;
    bool hitPath;
} AxsHG999LivePlacementEligibility;

typedef struct {
    bool active;
    AxsHG999LivePoint nativeCenter;
    AxsHG999LivePoint appliedCenter;
} AxsHG999LivePlacement;

static inline bool axs_hg999_liveFinite(double value) {
    return isfinite(value);
}

static inline bool axs_hg999_livePointValid(AxsHG999LivePoint point) {
    return axs_hg999_liveFinite(point.x) && axs_hg999_liveFinite(point.y);
}

static inline bool axs_hg999_livePointEqual(AxsHG999LivePoint left,
                                             AxsHG999LivePoint right) {
    /* UIKit 布局可有亚像素舍入；忽略极小噪声，避免误判为 native 改写。 */
    return fabs(left.x - right.x) <= 0.25 && fabs(left.y - right.y) <= 0.25;
}

static inline bool axs_hg999_liveRectValid(AxsHG999LiveRect rect) {
    return rect.width > 0.0 && rect.height > 0.0 &&
        axs_hg999_liveFinite(rect.x) && axs_hg999_liveFinite(rect.y) &&
        axs_hg999_liveFinite(rect.width) && axs_hg999_liveFinite(rect.height) &&
        axs_hg999_liveFinite(rect.x + rect.width) &&
        axs_hg999_liveFinite(rect.y + rect.height);
}

static inline bool axs_hg999_liveRectContains(AxsHG999LiveRect outer,
                                               AxsHG999LiveRect inner) {
    return axs_hg999_liveRectValid(outer) && axs_hg999_liveRectValid(inner) &&
        inner.x >= outer.x && inner.y >= outer.y &&
        inner.x + inner.width <= outer.x + outer.width &&
        inner.y + inner.height <= outer.y + outer.height;
}

static inline AxsHG999LiveRect axs_hg999_liveRectOffset(AxsHG999LiveRect rect,
                                                         AxsHG999LivePoint delta) {
    rect.x += delta.x;
    rect.y += delta.y;
    return rect;
}

static inline bool axs_hg999_liveAffineValid(AxsHG999LiveAffine transform) {
    return axs_hg999_liveFinite(transform.a) && axs_hg999_liveFinite(transform.b) &&
        axs_hg999_liveFinite(transform.c) && axs_hg999_liveFinite(transform.d) &&
        axs_hg999_liveFinite(transform.tx) && axs_hg999_liveFinite(transform.ty);
}

/* 只接受能由 axis-aligned 窗口矩形准确表达的变换；斜切/任意旋转未知即拒绝。 */
static inline bool axs_hg999_liveAffineRectIsAxisAligned(AxsHG999LiveAffine transform) {
    if (!axs_hg999_liveAffineValid(transform)) return false;
    double scale = fmax(1.0, fmax(fmax(fabs(transform.a), fabs(transform.b)),
                                 fmax(fabs(transform.c), fabs(transform.d))));
    double epsilon = scale * 1e-10;
    bool xHorizontal = fabs(transform.b) <= epsilon;
    bool xVertical = fabs(transform.a) <= epsilon;
    bool yHorizontal = fabs(transform.d) <= epsilon;
    bool yVertical = fabs(transform.c) <= epsilon;
    bool firstAxisValid = (xHorizontal != xVertical) &&
        (fabs(transform.a) > epsilon || fabs(transform.b) > epsilon);
    bool secondAxisValid = (yHorizontal != yVertical) &&
        (fabs(transform.c) > epsilon || fabs(transform.d) > epsilon);
    return firstAxisValid && secondAxisValid &&
        ((xHorizontal && yVertical) || (xVertical && yHorizontal));
}

static inline AxsHG999LivePoint axs_hg999_liveAffineApply(AxsHG999LiveAffine transform,
                                                           AxsHG999LivePoint point) {
    return (AxsHG999LivePoint){
        transform.a * point.x + transform.c * point.y + transform.tx,
        transform.b * point.x + transform.d * point.y + transform.ty
    };
}

static inline AxsHG999LivePoint axs_hg999_liveTransformVector(AxsHG999LiveAffine transform,
                                                               AxsHG999LivePoint vector) {
    return (AxsHG999LivePoint){
        transform.a * vector.x + transform.c * vector.y,
        transform.b * vector.x + transform.d * vector.y
    };
}

static inline bool axs_hg999_liveAffineInverse(AxsHG999LiveAffine transform,
                                                AxsHG999LiveAffine *inverse) {
    if (!inverse || !axs_hg999_liveAffineValid(transform)) return false;
    double determinant = transform.a * transform.d - transform.b * transform.c;
    double scale = fmax(1.0, fmax(fmax(fabs(transform.a), fabs(transform.b)),
                                 fmax(fabs(transform.c), fabs(transform.d))));
    if (!axs_hg999_liveFinite(determinant) || fabs(determinant) <= scale * scale * 1e-12)
        return false;
    double reciprocal = 1.0 / determinant;
    *inverse = (AxsHG999LiveAffine){
        transform.d * reciprocal,
        -transform.b * reciprocal,
        -transform.c * reciprocal,
        transform.a * reciprocal,
        (transform.c * transform.ty - transform.d * transform.tx) * reciprocal,
        (transform.b * transform.tx - transform.a * transform.ty) * reciprocal
    };
    return axs_hg999_liveAffineValid(*inverse);
}

static inline bool axs_hg999_liveTransformRect(AxsHG999LiveRect rect,
                                                AxsHG999LiveAffine transform,
                                                AxsHG999LiveRect *result) {
    if (!result || !axs_hg999_liveRectValid(rect) || !axs_hg999_liveAffineValid(transform))
        return false;
    AxsHG999LivePoint corners[4] = {
        {rect.x, rect.y}, {rect.x + rect.width, rect.y},
        {rect.x, rect.y + rect.height}, {rect.x + rect.width, rect.y + rect.height}
    };
    AxsHG999LivePoint first = axs_hg999_liveAffineApply(transform, corners[0]);
    double minX = first.x, maxX = first.x, minY = first.y, maxY = first.y;
    for (size_t index = 1; index < 4; index++) {
        AxsHG999LivePoint point = axs_hg999_liveAffineApply(transform, corners[index]);
        if (!axs_hg999_livePointValid(point)) return false;
        minX = fmin(minX, point.x); maxX = fmax(maxX, point.x);
        minY = fmin(minY, point.y); maxY = fmax(maxY, point.y);
    }
    *result = (AxsHG999LiveRect){minX, minY, maxX - minX, maxY - minY};
    return axs_hg999_liveRectValid(*result);
}

static inline bool axs_hg999_livePlacementEligible(AxsHG999LivePlacementEligibility eligibility) {
    return eligibility.featureEnabled && eligibility.confirmedStatusAndBottomContainer &&
        eligibility.confirmedInteractiveControl && eligibility.rendererSeparate &&
        eligibility.sameWindow && eligibility.visibleRootTabBar && eligibility.selectedPreview &&
        eligibility.stablePresentation && eligibility.hitPath;
}

/* 没有可见且被确认的真实底栏重叠时不产生位移。 */
static inline double axs_hg999_liveControlLift(AxsHG999LiveRect controls,
                                               AxsHG999LiveRect viewport,
                                               AxsHG999LiveRect bar) {
    if (!axs_hg999_liveRectValid(controls) || !axs_hg999_liveRectValid(viewport) ||
        !axs_hg999_liveRectValid(bar) || !axs_hg999_liveRectContains(viewport, controls))
        return 0.0;
    double controlsRight = controls.x + controls.width;
    double controlsBottom = controls.y + controls.height;
    double barRight = bar.x + bar.width;
    double barBottom = bar.y + bar.height;
    if (controls.x >= barRight || controlsRight <= bar.x ||
        controls.y >= barBottom || controlsBottom <= bar.y) return 0.0;
    double lift = viewport.y + viewport.height - bar.y;
    if (!axs_hg999_liveFinite(lift) || lift <= 0.0) return 0.0;
    AxsHG999LiveRect moved = axs_hg999_liveRectOffset(controls, (AxsHG999LivePoint){0.0, -lift});
    if (moved.y < viewport.y || moved.y + moved.height > bar.y) return 0.0;
    return lift;
}

/* UIView.hitTest 会逐层受 bounds 限制，即使 clipsToBounds 为 NO 也如此。 */
static inline double axs_hg999_liveControlLiftWithinHitBounds(
    AxsHG999LiveRect controls, AxsHG999LiveRect viewport, AxsHG999LiveRect bar,
    const AxsHG999LiveRect *ancestorBounds, size_t ancestorCount) {
    if (ancestorCount && !ancestorBounds) return 0.0;
    double lift = axs_hg999_liveControlLift(controls, viewport, bar);
    if (lift <= 0.0) return 0.0;
    AxsHG999LiveRect moved = axs_hg999_liveRectOffset(controls, (AxsHG999LivePoint){0.0, -lift});
    for (size_t index = 0; index < ancestorCount; index++)
        if (!axs_hg999_liveRectContains(ancestorBounds[index], moved)) return 0.0;
    return lift;
}

/* 若当前 center 仍是本模块最后写入值，沿用原生基线；native later write 则重新基线。 */
static inline AxsHG999LivePoint axs_hg999_livePlacementObserve(AxsHG999LivePlacement *placement,
                                                                AxsHG999LivePoint currentCenter) {
    if (placement && placement->active &&
        axs_hg999_livePointEqual(currentCenter, placement->appliedCenter))
        return placement->nativeCenter;
    if (placement) {
        placement->active = false;
        placement->nativeCenter = currentCenter;
        placement->appliedCenter = currentCenter;
    }
    return currentCenter;
}

static inline void axs_hg999_livePlacementApply(AxsHG999LivePlacement *placement,
                                                 AxsHG999LivePoint nativeCenter,
                                                 AxsHG999LivePoint delta) {
    if (!placement) return;
    placement->nativeCenter = nativeCenter;
    placement->appliedCenter = (AxsHG999LivePoint){nativeCenter.x + delta.x,
                                                    nativeCenter.y + delta.y};
    placement->active = true;
}

/* 只在 current 仍与插件值相同的时候复原；外部 center 写入永不反向覆盖。 */
static inline bool axs_hg999_livePlacementRestore(AxsHG999LivePlacement *placement,
                                                    AxsHG999LivePoint currentCenter,
                                                    AxsHG999LivePoint *restoredCenter) {
    if (!placement || !restoredCenter) return false;
    bool ownsCurrent = placement->active &&
        axs_hg999_livePointEqual(currentCenter, placement->appliedCenter);
    *restoredCenter = ownsCurrent ? placement->nativeCenter : currentCenter;
    placement->active = false;
    return ownsCurrent;
}

#endif /* AXS_HG999_LIVE_PREVIEW_GEOMETRY_H */
