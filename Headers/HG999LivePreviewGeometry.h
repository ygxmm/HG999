#ifndef HG999_LIVE_PREVIEW_GEOMETRY_H
#define HG999_LIVE_PREVIEW_GEOMETRY_H

#include <math.h>
#include <stdbool.h>
#include <stddef.h>

typedef struct { double x, y, width, height; } HG999LiveRect;
typedef struct { double x, y; } HG999LivePoint;
typedef struct { double a, b, c, d, tx, ty; } HG999LiveAffine;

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
} HG999LivePlacementEligibility;

typedef struct {
    bool active;
    HG999LivePoint nativeCenter;
    HG999LivePoint appliedCenter;
} HG999LivePlacement;

static inline bool hg999_liveFinite(double value) {
    return isfinite(value);
}

static inline bool hg999_livePointValid(HG999LivePoint point) {
    return hg999_liveFinite(point.x) && hg999_liveFinite(point.y);
}

static inline bool hg999_livePointEqual(HG999LivePoint left,
                                             HG999LivePoint right) {
    /* UIKit 布局可有亚像素舍入；忽略极小噪声，避免误判为原生改写。 */
    return fabs(left.x - right.x) <= 0.25 && fabs(left.y - right.y) <= 0.25;
}

static inline bool hg999_liveRectValid(HG999LiveRect rect) {
    return rect.width > 0.0 && rect.height > 0.0 &&
        hg999_liveFinite(rect.x) && hg999_liveFinite(rect.y) &&
        hg999_liveFinite(rect.width) && hg999_liveFinite(rect.height) &&
        hg999_liveFinite(rect.x + rect.width) &&
        hg999_liveFinite(rect.y + rect.height);
}

static inline bool hg999_liveRectContains(HG999LiveRect outer,
                                               HG999LiveRect inner) {
    return hg999_liveRectValid(outer) && hg999_liveRectValid(inner) &&
        inner.x >= outer.x && inner.y >= outer.y &&
        inner.x + inner.width <= outer.x + outer.width &&
        inner.y + inner.height <= outer.y + outer.height;
}

static inline HG999LiveRect hg999_liveRectOffset(HG999LiveRect rect,
                                                         HG999LivePoint delta) {
    rect.x += delta.x;
    rect.y += delta.y;
    return rect;
}

static inline bool hg999_liveAffineValid(HG999LiveAffine transform) {
    return hg999_liveFinite(transform.a) && hg999_liveFinite(transform.b) &&
        hg999_liveFinite(transform.c) && hg999_liveFinite(transform.d) &&
        hg999_liveFinite(transform.tx) && hg999_liveFinite(transform.ty);
}

/* 只接受能由与坐标轴对齐的窗口矩形准确表达的变换；斜切/任意旋转未知时即拒绝。 */
static inline bool hg999_liveAffineRectIsAxisAligned(HG999LiveAffine transform) {
    if (!hg999_liveAffineValid(transform)) return false;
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

static inline HG999LivePoint hg999_liveAffineApply(HG999LiveAffine transform,
                                                           HG999LivePoint point) {
    return (HG999LivePoint){
        transform.a * point.x + transform.c * point.y + transform.tx,
        transform.b * point.x + transform.d * point.y + transform.ty
    };
}

static inline HG999LivePoint hg999_liveTransformVector(HG999LiveAffine transform,
                                                               HG999LivePoint vector) {
    return (HG999LivePoint){
        transform.a * vector.x + transform.c * vector.y,
        transform.b * vector.x + transform.d * vector.y
    };
}

static inline bool hg999_liveAffineInverse(HG999LiveAffine transform,
                                                HG999LiveAffine *inverse) {
    if (!inverse || !hg999_liveAffineValid(transform)) return false;
    double determinant = transform.a * transform.d - transform.b * transform.c;
    double scale = fmax(1.0, fmax(fmax(fabs(transform.a), fabs(transform.b)),
                                 fmax(fabs(transform.c), fabs(transform.d))));
    if (!hg999_liveFinite(determinant) || fabs(determinant) <= scale * scale * 1e-12)
        return false;
    double reciprocal = 1.0 / determinant;
    *inverse = (HG999LiveAffine){
        transform.d * reciprocal,
        -transform.b * reciprocal,
        -transform.c * reciprocal,
        transform.a * reciprocal,
        (transform.c * transform.ty - transform.d * transform.tx) * reciprocal,
        (transform.b * transform.tx - transform.a * transform.ty) * reciprocal
    };
    return hg999_liveAffineValid(*inverse);
}

static inline bool hg999_liveTransformRect(HG999LiveRect rect,
                                                HG999LiveAffine transform,
                                                HG999LiveRect *result) {
    if (!result || !hg999_liveRectValid(rect) || !hg999_liveAffineValid(transform))
        return false;
    HG999LivePoint corners[4] = {
        {rect.x, rect.y}, {rect.x + rect.width, rect.y},
        {rect.x, rect.y + rect.height}, {rect.x + rect.width, rect.y + rect.height}
    };
    HG999LivePoint first = hg999_liveAffineApply(transform, corners[0]);
    double minX = first.x, maxX = first.x, minY = first.y, maxY = first.y;
    for (size_t index = 1; index < 4; index++) {
        HG999LivePoint point = hg999_liveAffineApply(transform, corners[index]);
        if (!hg999_livePointValid(point)) return false;
        minX = fmin(minX, point.x); maxX = fmax(maxX, point.x);
        minY = fmin(minY, point.y); maxY = fmax(maxY, point.y);
    }
    *result = (HG999LiveRect){minX, minY, maxX - minX, maxY - minY};
    return hg999_liveRectValid(*result);
}

static inline bool hg999_livePlacementEligible(HG999LivePlacementEligibility eligibility) {
    return eligibility.featureEnabled && eligibility.confirmedStatusAndBottomContainer &&
        eligibility.confirmedInteractiveControl && eligibility.rendererSeparate &&
        eligibility.sameWindow && eligibility.visibleRootTabBar && eligibility.selectedPreview &&
        eligibility.stablePresentation && eligibility.hitPath;
}

/* 没有可见且被确认的真实底栏重叠时不产生位移。 */
static inline double hg999_liveControlLift(HG999LiveRect controls,
                                               HG999LiveRect viewport,
                                               HG999LiveRect bar) {
    if (!hg999_liveRectValid(controls) || !hg999_liveRectValid(viewport) ||
        !hg999_liveRectValid(bar) || !hg999_liveRectContains(viewport, controls))
        return 0.0;
    double controlsRight = controls.x + controls.width;
    double controlsBottom = controls.y + controls.height;
    double barRight = bar.x + bar.width;
    double barBottom = bar.y + bar.height;
    if (controls.x >= barRight || controlsRight <= bar.x ||
        controls.y >= barBottom || controlsBottom <= bar.y) return 0.0;
    double lift = viewport.y + viewport.height - bar.y;
    if (!hg999_liveFinite(lift) || lift <= 0.0) return 0.0;
    HG999LiveRect moved = hg999_liveRectOffset(controls, (HG999LivePoint){0.0, -lift});
    if (moved.y < viewport.y || moved.y + moved.height > bar.y) return 0.0;
    return lift;
}

/* UIView.hitTest 会逐层受 bounds 限制，即使 clipsToBounds 为 NO 也如此。 */
static inline double hg999_liveControlLiftWithinHitBounds(
    HG999LiveRect controls, HG999LiveRect viewport, HG999LiveRect bar,
    const HG999LiveRect *ancestorBounds, size_t ancestorCount) {
    if (ancestorCount && !ancestorBounds) return 0.0;
    double lift = hg999_liveControlLift(controls, viewport, bar);
    if (lift <= 0.0) return 0.0;
    HG999LiveRect moved = hg999_liveRectOffset(controls, (HG999LivePoint){0.0, -lift});
    for (size_t index = 0; index < ancestorCount; index++)
        if (!hg999_liveRectContains(ancestorBounds[index], moved)) return 0.0;
    return lift;
}

/* 若当前 center 仍是本模块最后写入值，沿用原生基线；若之后有原生写入，则重新建立基线。 */
static inline HG999LivePoint hg999_livePlacementObserve(HG999LivePlacement *placement,
                                                                HG999LivePoint currentCenter) {
    if (placement && placement->active &&
        hg999_livePointEqual(currentCenter, placement->appliedCenter))
        return placement->nativeCenter;
    if (placement) {
        placement->active = false;
        placement->nativeCenter = currentCenter;
        placement->appliedCenter = currentCenter;
    }
    return currentCenter;
}

static inline void hg999_livePlacementApply(HG999LivePlacement *placement,
                                                 HG999LivePoint nativeCenter,
                                                 HG999LivePoint delta) {
    if (!placement) return;
    placement->nativeCenter = nativeCenter;
    placement->appliedCenter = (HG999LivePoint){nativeCenter.x + delta.x,
                                                    nativeCenter.y + delta.y};
    placement->active = true;
}

/* 只在 current 仍与插件值相同的时候复原；外部 center 写入永不反向覆盖。 */
static inline bool hg999_livePlacementRestore(HG999LivePlacement *placement,
                                                    HG999LivePoint currentCenter,
                                                    HG999LivePoint *restoredCenter) {
    if (!placement || !restoredCenter) return false;
    bool ownsCurrent = placement->active &&
        hg999_livePointEqual(currentCenter, placement->appliedCenter);
    *restoredCenter = ownsCurrent ? placement->nativeCenter : currentCenter;
    placement->active = false;
    return ownsCurrent;
}

#endif /* HG999_LIVE_PREVIEW_GEOMETRY_H */
