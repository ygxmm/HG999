/* 主机测试直接编译生产纯 C 策略；不模拟 UIKit 实现。 */
#include <assert.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include "HG999HomeElementPolicy.h"

int main(int argc, char **argv) {
    const bool emit = argc == 2 && strcmp(argv[1], "--emit-tables") == 0;
    unsigned display_cases = 0, rank_cases = 0, setting_cases = 0;
    for (int native = 0; native <= 1; ++native)
    for (int configured = 0; configured <= 1; ++configured)
    for (int home = 0; home <= 1; ++home)
    for (int recognized = 0; recognized <= 1; ++recognized) {
        const bool expected = native && !(configured && home && recognized);
        const bool actual = hg999_homeElementShouldDisplay(native, configured, home, recognized);
        assert(actual == expected);
        /* 原生关态不能被插件恢复为开；未知项、非首页与开关关态必须透传。 */
        assert(native || !actual);
        if (!configured || !home || !recognized) assert(actual == (bool)native);
        if (emit) printf("DISPLAY %d %d %d %d %d\n", native, configured, home, recognized, actual);
        ++display_cases;
    }

    for (int master = 0; master <= 1; ++master)
    for (int author = 0; author <= 1; ++author)
    for (int rank = 0; rank <= 1; ++rank)
    for (int series = 0; series <= 1; ++series)
    for (int native = 0; native <= 1; ++native)
    for (int home = 0; home <= 1; ++home)
    for (int recognized = 0; recognized <= 1; ++recognized) {
        assert(hg999_homeElementShouldDisplay(native, master && author, home, true)
               == (bool)(native && !(master && author && home)));
        assert(hg999_homeElementShouldDisplay(native, master && rank, home, recognized)
               == (bool)(native && !(master && rank && home && recognized)));
        assert(hg999_homeElementShouldDisplay(native, master && series, home, true)
               == (bool)(native && !(master && series && home)));
        ++setting_cases;
    }

    const int recs[] = {INT_MIN, -1, 0, 1, 8, 9, 10, 14, 15, 16, 52, 53, 54, INT_MAX};
    const long long datas[] = {LLONG_MIN, -1, 0, 1, 2, LLONG_MAX};
    for (unsigned i = 0; i < sizeof(recs) / sizeof(recs[0]); ++i)
    for (unsigned j = 0; j < sizeof(datas) / sizeof(datas[0]); ++j)
    for (int route = HG999HomeReasonOther; route <= HG999HomeReasonNoRoute; ++route)
    for (int rank = 0; rank <= 1; ++rank)
    for (int ads = 0; ads <= 1; ++ads)
    for (int series = 0; series <= 1; ++series) {
        const bool actual = hg999_homeReasonMatchesEnabledFilter(recs[i], datas[j], route, rank, ads, series);
        bool expected = false;
        if (datas[j] == 1) {
            if (recs[i] == 9 && route == HG999HomeReasonRank) expected = rank;
            if (recs[i] == 53 && route == HG999HomeReasonCircle) expected = ads;
            if (recs[i] == 15 && route == HG999HomeReasonNoRoute) expected = series;
        }
        assert(actual == expected);
        if (emit) printf("REASON %d %lld %d %d %d %d %d\n", recs[i], datas[j], route, rank, ads, series, actual);
        ++rank_cases;
    }
    /* 两个独立偏好都可单独隐藏圈子入口，关闭其中一个不覆盖另一个。 */
    unsigned circle_setting_cases = 0;
    for (int featuredFilter = 0; featuredFilter <= 1; ++featuredFilter)
    for (int homeCircleHide = 0; homeCircleHide <= 1; ++homeCircleHide) {
        const bool enabled = hg999_homeCircleFilterEnabled(featuredFilter, homeCircleHide);
        assert(enabled == (bool)(featuredFilter || homeCircleHide));
        assert(hg999_homeReasonMatchesEnabledFilter(53, 1, HG999HomeReasonCircle,
                                                    false, enabled, false) == enabled);
        assert(!hg999_homeReasonMatchesEnabledFilter(53, 1, HG999HomeReasonOther,
                                                     false, enabled, false));
        ++circle_setting_cases;
    }

    /* 现场收藏月榜：分类无 videoId，与当前卡片的 primary reason 为同一对象。 */
    const bool monthly = hg999_homeReasonMatchesEnabledFilter(9, 1, HG999HomeReasonRank, true, false, false);
    assert(monthly && hg999_homeReasonBelongsToCard(false, false, true));
    assert(!hg999_homeElementShouldDisplay(true, true, true,
        monthly && hg999_homeReasonBelongsToCard(false, false, true)));
    /* 回收后还挂着前一张卡的 reason，即使类型和路由相同也必须透传。 */
    assert(!hg999_homeReasonBelongsToCard(false, false, false));
    assert(!hg999_homeReasonBelongsToCard(true, false, true));
    assert(hg999_homeReasonBelongsToCard(true, true, false));
    assert(hg999_homeElementShouldDisplay(true, true, true,
        hg999_homeReasonMatchesEnabledFilter(8, 1, HG999HomeReasonRank, true, true, true)));
    const bool circle = hg999_homeReasonMatchesEnabledFilter(53, 1, HG999HomeReasonCircle, false, true, false);
    assert(circle && hg999_homeReasonBelongsToCard(true, true, false));
    assert(!hg999_homeElementShouldDisplay(true, true, true, circle));
    assert(hg999_homeElementShouldDisplay(true, true, true,
        circle && hg999_homeReasonBelongsToCard(true, false, false)));
    assert(hg999_homeElementShouldDisplay(true, false, true, monthly));
    assert(hg999_homeElementShouldDisplay(true, true, false, monthly));

    /* 现场系列剧没有 schema、contentSchema 或 videoId。 */
    const bool series = hg999_homeReasonMatchesEnabledFilter(15, 1, HG999HomeReasonNoRoute, false, false, true);
    assert(series && hg999_homeReasonBelongsToCard(false, false, true));
    assert(!hg999_homeElementShouldDisplay(true, true, true, series));
    assert(hg999_homeElementShouldDisplay(true, true, false, series));

    unsigned restoration_cases = 0;
    for (unsigned long pending = 0; pending <= 3; ++pending)
    for (unsigned long ready = 0; ready <= 3; ++ready) {
        const unsigned long actual = hg999_homePendingAfterRefreshBegins(pending, ready);
        assert(actual == (pending & ~ready));
        assert((actual & ~ready) == (pending & ~ready));
        ++restoration_cases;
    }
    /* 作者声明先刷新，另一条未就绪时保留其恢复位。 */
    unsigned long pending = 3;
    pending = hg999_homePendingAfterRefreshBegins(pending, 1);
    assert(pending == 2);
    pending = hg999_homePendingAfterRefreshBegins(pending, 2);
    pending |= 2; /* 原生刷新期间再次否决，保留新记账。 */
    assert(pending == 2);
    printf("PASS production C: %u visibility, %u independent/master, %u recommendation filter combinations, %u circle-setting combinations, %u restoration cases\n",
           display_cases, setting_cases, rank_cases, circle_setting_cases, restoration_cases);
    return 0;
}
