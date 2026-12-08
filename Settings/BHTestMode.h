//
//  BHTestMode.h
//
//  Diagnostics -> Test Mode. Armed from settings, it runs for one launch only:
//    - every on/off setting in BHIManager reads as on (except the few in BHTestModeExcludedKeys),
//      without touching the saved settings
//    - every hook in Tweak.x counts its calls (BH_HIT at the top of each hooked method)
//    - some features record what they actually changed (BHTestNote)
//  The report lists each hook as fired / never fired, plus those notes.
//

#import <Foundation/Foundation.h>
#include <stdatomic.h>

typedef struct BHHitSite {
    _Atomic long long count;
    _Atomic int registered;
    const char *function;   // Logos function name, e.g. _logos_method$_ungrouped$TUXLabel$setText$
    struct BHHitSite *next;
} BHHitSite;

#ifdef __cplusplus
extern "C" {
#endif

BOOL BHTestModeActive(void);                  // this launch only
void BHTestModeArmForNextLaunch(BOOL armed);  // Diagnostics switch
BOOL BHTestModeArmedForNextLaunch(void);
NSSet<NSString *> *BHTestModeExcludedKeys(void); // settings test mode leaves as saved
BOOL BHTestModeFlag(NSString *key);           // BHIManager's on/off settings read through this
void BHRecordHit(BHHitSite *site, const char *function);
void BHTestNote(NSString *key, NSString *value); // keeps the latest value and a count per key
NSString *BHTestModeReport(void);

#ifdef __cplusplus
}
#endif

// First statement of every hooked method in Tweak.x (tools/add_hook_hits.pl adds it).
// Costs one load and a branch when test mode is off.
#define BH_HIT() do { static BHHitSite _bhHitSite; BHRecordHit(&_bhHitSite, __func__); } while (0)
