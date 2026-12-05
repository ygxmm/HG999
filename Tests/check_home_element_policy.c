/* 主机测试直接编译生产纯 C 策略；不模拟 UIKit 实现。 */
#include <assert.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include "AxsHG999HomeElementPolicy.h"

int main(int argc, char **argv) {
    const bool emit = argc == 2 && strcmp(argv[1], "--emit-tables") == 0;
    unsigned display_cases = 0, rank_cases = 0, setting_cases = 0;
    for (int native = 0; native <= 1; ++native)
    for (int configured = 0; configured <= 1; ++configured)
    for (int home = 0; home <= 1; ++home)
    for (int recognized = 0; recognized <= 1; ++recognized) {
        const bool expected = native && !(configured && home && recognized);
        const bool actual = axs_hg999_homeElementShouldDisplay(native, configured, home, recognized);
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
        assert(axs_hg999_homeElementShouldDisplay(native, master && author, home, true)
               == (bool)(native && !(master && author && home)));
        assert(axs_hg999_homeElementShouldDisplay(native, master && rank, home, recognized)
               == (bool)(native && !(master && rank && home && recognized)));
        assert(axs_hg999_homeElementShouldDisplay(native, master && series, home, true)
               == (bool)(native && !(master && series && home)));
        ++setting_cases;
    }

    const int recs[] = {INT_MIN, -1, 0, 1, 8, 9, 10, 52, 53, 54, INT_MAX};
    const long long datas[] = {LLONG_MIN, -1, 0, 1, 2, LLONG_MAX};
    for (unsigned i = 0; i < sizeof(recs) / sizeof(recs[0]); ++i)
    for (unsigned j = 0; j < sizeof(datas) / sizeof(datas[0]); ++j)
    for (int route = AxsHG999HomeReasonOther; route <= AxsHG999HomeReasonCircle; ++route)
    for (int rank = 0; rank <= 1; ++rank)
    for (int ads = 0; ads <= 1; ++ads) {
        const bool actual = axs_hg999_homeReasonMatchesEnabledFilter(recs[i], datas[j], route, rank, ads);
        bool expected = false;
        if (datas[j] == 1) {
            if (recs[i] == 9 && route == AxsHG999HomeReasonRank) expected = rank;
            if (recs[i] == 53 && route == AxsHG999HomeReasonCircle) expected = ads;
        }
        assert(actual == expected);
        if (emit) printf("REASON %d %lld %d %d %d %d\n", recs[i], datas[j], route, rank, ads, actual);
        ++rank_cases;
    }
    /* 现场收藏月榜：分类无 videoId，与当前卡片的 primary reason 为同一对象。 */
    const bool monthly = axs_hg999_homeReasonMatchesEnabledFilter(9, 1, AxsHG999HomeReasonRank, true, false);
    assert(monthly && axs_hg999_homeReasonBelongsToCard(false, false, true));
    assert(!axs_hg999_homeElementShouldDisplay(true, true, true,
        monthly && axs_hg999_homeReasonBelongsToCard(false, false, true)));
    /* 回收后还挂着前一张卡的 reason，即使类型和路由相同也必须透传。 */
    assert(!axs_hg999_homeReasonBelongsToCard(false, false, false));
    assert(!axs_hg999_homeReasonBelongsToCard(true, false, true));
    assert(axs_hg999_homeReasonBelongsToCard(true, true, false));
    assert(axs_hg999_homeElementShouldDisplay(true, true, true,
        axs_hg999_homeReasonMatchesEnabledFilter(8, 1, AxsHG999HomeReasonRank, true, true)));
    const bool circle = axs_hg999_homeReasonMatchesEnabledFilter(53, 1, AxsHG999HomeReasonCircle, false, true);
    assert(circle && axs_hg999_homeReasonBelongsToCard(true, true, false));
    assert(!axs_hg999_homeElementShouldDisplay(true, true, true, circle));
    assert(axs_hg999_homeElementShouldDisplay(true, true, true,
        circle && axs_hg999_homeReasonBelongsToCard(true, false, false)));
    assert(axs_hg999_homeElementShouldDisplay(true, false, true, monthly));
    assert(axs_hg999_homeElementShouldDisplay(true, true, false, monthly));

    unsigned restoration_cases = 0;
    for (unsigned long pending = 0; pending <= 7; ++pending)
    for (unsigned long ready = 0; ready <= 7; ++ready) {
        const unsigned long actual = axs_hg999_homePendingAfterRefreshBegins(pending, ready);
        assert(actual == (pending & ~ready));
        assert((actual & ~ready) == (pending & ~ready));
        ++restoration_cases;
    }
    /* 作者和榜单可恢复时先消费；预约条 manager 未就绪的恢复位必须保留。 */
    unsigned long pending = 7;
    pending = axs_hg999_homePendingAfterRefreshBegins(pending, 3);
    assert(pending == 4);
    pending = axs_hg999_homePendingAfterRefreshBegins(pending, 4);
    pending |= 4; /* 原生刷新期间 gate 再次否决，新恢复位不能被返回后的旧记账覆盖。 */
    assert(pending == 4);
    printf("PASS production C: %u visibility, %u independent/master, %u recommendation filter combinations, %u restoration cases\n",
           display_cases, setting_cases, rank_cases, restoration_cases);
    return 0;
}
