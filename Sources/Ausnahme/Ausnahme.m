#import "Ausnahme.h"

NSException * _Nullable NischeAusnahmeFangen(NS_NOESCAPE void (^block)(void)) {
    @try {
        block();
        return nil;
    } @catch (NSException *ausnahme) {
        return ausnahme;
    }
}
