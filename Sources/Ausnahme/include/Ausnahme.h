#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Führt `block` aus und fängt eine Objective-C-Ausnahme ab. Swift kann solche Ausnahmen nicht fangen: Wirft
/// ein System-Framework eine (etwa AVAudioEngine, wenn das Mikrofon mitten im Einrichten wechselt), stürzt die
/// App sonst ab. Rückgabe: die Ausnahme, oder nil, wenn alles glatt lief.
NSException * _Nullable NischeAusnahmeFangen(NS_NOESCAPE void (^block)(void));

NS_ASSUME_NONNULL_END
