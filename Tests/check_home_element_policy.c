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
    for (int native = 0; native <= 1; ++native)
    for (int home = 0; home <= 1; ++home)
    for (int recognized = 0; recognized <= 1; ++recognized) {
        assert(axs_hg999_homeElementShouldDisplay(native, master && author, home, true)
               == (bool)(native && !(master && author && home)));
        assert(axs_hg999_homeElementShouldDisplay(native, master && rank, home, recognized)
               == (bool)(native && !(master && rank && home && recognized)));
        ++setting_cases;
    }

    for (int rec = -32; rec <= 32; ++rec)
    for (long long data = -8; data <= 8; ++data)
    for (int route = 0; route <= 1; ++route) {
        assert(axs_hg999_homeRankIsRecognized(rec, data, route)
               == (bool)(rec == 9 && data == 1 && route));
        ++rank_cases;
    }
    const int recs[] = {INT_MIN, -1, 0, 1, 8, 9, 10, INT_MAX};
    const long long datas[] = {LLONG_MIN, -1, 0, 1, 2, LLONG_MAX};
    for (unsigned i = 0; i < sizeof(recs) / sizeof(recs[0]); ++i)
    for (unsigned j = 0; j < sizeof(datas) / sizeof(datas[0]); ++j)
    for (int route = 0; route <= 1; ++route) {
        const bool actual = axs_hg999_homeRankIsRecognized(recs[i], datas[j], route);
        assert(actual == (bool)(recs[i] == 9 && datas[j] == 1 && route));
        if (emit) printf("RANK %d %lld %d %d\n", recs[i], datas[j], route, actual);
        ++rank_cases;
    }
    unsigned restoration_cases = 0;
    for (unsigned long pending = 0; pending <= 3; ++pending)
    for (unsigned long ready = 0; ready <= 3; ++ready) {
        const unsigned long actual = axs_hg999_homePendingAfterRefreshBegins(pending, ready);
        assert(actual == (pending & ~ready));
        assert((actual & ~ready) == (pending & ~ready));
        ++restoration_cases;
    }
    /* 原先两项隐藏，作者暂未就绪：只消费已刷新的榜单位，作者保留待恢复。 */
    unsigned long pending = 3;
    pending = axs_hg999_homePendingAfterRefreshBegins(pending, 2);
    assert(pending == 1);
    pending = axs_hg999_homePendingAfterRefreshBegins(pending, 1);
    pending |= 1; /* 原生刷新期间 gate 再次否决，新标记不得被返回后覆盖。 */
    assert(pending == 1);
    printf("PASS production C: %u visibility, %u independent/master, %u rank recognition, %u restoration cases\n",
           display_cases, setting_cases, rank_cases, restoration_cases);
    return 0;
}
