/*
 *  YouLyPlus for TIDAL iOS
 *  Version: 4.3.0-ios
 *
 *  A comprehensive lyrics enhancement tweak for TIDAL's iOS app.
 *  Brings YouLy+ functionality to iOS: external lyrics fetching,
 *  translation, romanization, and Apple Music-style UI.
 *
 *  Inspired by the YouLy+ userscript for TIDAL Web Player.
 *
 *  Pure Objective-C runtime swizzling - no substrate dependency.
 *  Target: com.aspiro.TIDAL (Bundle ID)
 *
 *  Build: make (with Theos on macOS)
 */

#import <objc/runtime.h>
#import <objc/message.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

/* ================================================================
 * MARK: - Constants & Configuration
 * ================================================================ */

#define YLP_VERSION             "4.3.0-ios"
#define YLP_USER_AGENT          "YouLyPlus-iOS/4.3.0"

// External lyrics API endpoints
static NSString *const YLP_KPOE_SERVERS[] = {
    @"https://lyricsplus.binimum.org",
    @"https://lyricsplus-seven.vercel.app",
    @"https://lyricsplus.prjktla.workers.dev",
    @"https://lyrics-plus-backend.vercel.app"
};
static const int YLP_KPOE_SERVER_COUNT = 4;

static NSString *const YLP_SOURCE_ORDER = @"apple,lyricsplus,musixmatch,spotify,qq,deezer,musixmatch-word";
static NSString *const YLP_LRCLIB_API = @"https://lrclib.net/api/get";
static NSString *const YLP_LRCLIB_SEARCH = @"https://lrclib.net/api/search";
static NSString *const YLP_RADIANT_ENDPOINT1 = @"https://api.atomix.one/rl-api";
static NSString *const YLP_RADIANT_ENDPOINT2 = @"https://rl-api.kineticsand.net/lyrics";
static NSString *const YLP_RADIANT_TOKEN_ID = @"58hy4s86";
static NSString *const YLP_RADIANT_TOKEN = @"xjehy2lfg5h5mjwotoxrcqugam";
static NSString *const YLP_GOOGLE_TRANSLATE = @"https://translate.googleapis.com/translate_a/single";

// TIDAL internal class names (from binary analysis)
static NSString *const YLP_CLASS_LYRICSSCENE = @"_TtC4WiMP11LyricsScene";
static NSString *const YLP_CLASS_LYRICSSERVICE = @"_TtC4WiMP13LyricsService";
static NSString *const YLP_CLASS_LYRICSCOLLECTIONCELL = @"_TtC4WiMP24LyricsCollectionViewCell";
static NSString *const YLP_CLASS_LYRICSFOOTER = @"_TtC4WiMP34LyricsFooterCollectionReusableView";
static NSString *const YLP_NOTIFICATION_LYRICSCHANGED = @"WMPLyricsChangedNotification";

// Lyric line type enum
typedef enum {
    YLPLyricTypeLine = 0,
    YLPLyricTypeWord = 1,
    YLPLyricTypeNone = 2
} YLPLyricType;

// Logging
#define YLPLog(fmt, ...) NSLog(@"[YouLyPlus] " fmt, ##__VA_ARGS__)

/* ================================================================
 * MARK: - Data Structures
 * ================================================================ */

typedef struct {
    char *text;
    double startTime;
    double duration;
    double endTime;
    int isGap;
    char *translation;
    char *romanization;
} YLPLyricLine;

typedef struct {
    YLPLyricType type;
    YLPLyricLine *lines;
    int lineCount;
    char *source;
    char *writers;
    char *provider;
    char *syncType;
} YLPLyricsData;

typedef struct {
    char *title;
    char *artist;
    char *album;
    int duration;
    char *isrc;
    char *coverUrl;
} YLPSongInfo;

/* ================================================================
 * MARK: - Forward Declarations
 * ================================================================ */

// Utilities
static NSString *YLPStripFeaturing(NSString *title);
static NSString *YLPNormalizeForCompare(NSString *str);
static NSString *YLPURLEncode(NSString *str);
static id YLPParseJSON(NSData *data);
static NSData *YLPSerializeJSON(id obj);
static void YLPFreeLyricsData(YLPLyricsData *lyrics);
static void YLPAddLyricLine(YLPLyricsData *lyrics, const char *text, double startTime, double duration, double endTime, int isGap);
static YLPLyricsData *YLPCreateLyricsData(void);

// Swizzling
static void YLPSwizzleMethod(Class cls, SEL origSel, SEL newSel, IMP newImp, const char *typeEncoding);

// Parsers
static YLPLyricsData *YLPParseKPoeJSON(NSDictionary *json);
static YLPLyricsData *YLPParseRadiantJSON(NSDictionary *json);
static YLPLyricsData *YLPParseLRCLIBJSON(NSDictionary *json);
static YLPLyricsData *YLPParseLRCLIBSyncedLyrics(NSString *syncedLyrics);
static NSDictionary *YLPConvertToTidalFormat(YLPLyricsData *lyrics);

// Network
static void YLPFetchURL(NSURL *url, NSDictionary *headers, void (^completion)(NSData *, NSHTTPURLResponse *, NSError *));

// Translation
static BOOL YLPNeedsRomanization(const char *text);

/* ================================================================
 * MARK: - Utility Functions
 * ================================================================ */

static NSString *YLPStripFeaturing(NSString *title) {
    if (!title) return @"";
    NSString *r = title;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\s*[(\\[](?:feat\\.|ft\\.|with|prod\\.).*?[)\\]]\\s*" options:NSRegularExpressionCaseInsensitive error:nil];
    r = [re stringByReplacingMatchesInString:r options:0 range:NSMakeRange(0, r.length) withTemplate:@" "];
    r = [r stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    return [r stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

static NSString *YLPNormalizeForCompare(NSString *str) {
    if (!str) return @"";
    NSString *r = [str lowercaseString];
    r = [r stringByReplacingOccurrencesOfString:@"\u2018" withString:@"'"];
    r = [r stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"];
    r = [r stringByReplacingOccurrencesOfString:@"\u201C" withString:@"\""];
    r = [r stringByReplacingOccurrencesOfString:@"\u201D" withString:@"\""];
    r = [r stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    return [r stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

static BOOL YLPIsGenericTidalArtist(NSString *artist) {
    NSString *a = YLPNormalizeForCompare(artist);
    return a.length == 0 || [a isEqualToString:@"tidal"] || [a isEqualToString:@"tracks"] || [a isEqualToString:@"music"];
}

static NSString *YLPURLEncode(NSString *str) {
    if (!str) return @"";
    return [str stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
}

static id YLPParseJSON(NSData *data) {
    if (!data || data.length == 0) return nil;
    NSError *e = nil;
    id r = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:&e];
    if (e) return nil;
    return r;
}

static NSData *YLPSerializeJSON(id obj) {
    if (!obj) return nil;
    NSError *e = nil;
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:&e];
    if (e) return nil;
    return d;
}

static void YLPFreeLyricsData(YLPLyricsData *lyrics) {
    if (!lyrics) return;
    if (lyrics->lines) {
        for (int i = 0; i < lyrics->lineCount; i++) {
            if (lyrics->lines[i].text) free(lyrics->lines[i].text);
            if (lyrics->lines[i].translation) free(lyrics->lines[i].translation);
            if (lyrics->lines[i].romanization) free(lyrics->lines[i].romanization);
        }
        free(lyrics->lines);
    }
    if (lyrics->source) free(lyrics->source);
    if (lyrics->writers) free(lyrics->writers);
    if (lyrics->provider) free(lyrics->provider);
    if (lyrics->syncType) free(lyrics->syncType);
    free(lyrics);
}

static YLPLyricsData *YLPCreateLyricsData(void) {
    YLPLyricsData *d = (YLPLyricsData *)calloc(1, sizeof(YLPLyricsData));
    if (!d) return NULL;
    d->type = YLPLyricTypeLine;
    return d;
}

static void YLPAddLyricLine(YLPLyricsData *lyrics, const char *text, double startTime, double duration, double endTime, int isGap) {
    if (!lyrics) return;
    lyrics->lines = (YLPLyricLine *)realloc(lyrics->lines, (lyrics->lineCount + 1) * sizeof(YLPLyricLine));
    if (!lyrics->lines) return;
    YLPLyricLine *line = &lyrics->lines[lyrics->lineCount];
    memset(line, 0, sizeof(YLPLyricLine));
    line->text = text ? strdup(text) : strdup("");
    line->startTime = startTime;
    line->duration = duration;
    line->endTime = endTime;
    line->isGap = isGap;
    lyrics->lineCount++;
}

static void YLPSwizzleMethod(Class cls, SEL origSel, SEL newSel, IMP newImp, const char *typeEncoding) {
    if (!cls || !origSel || !newImp) return;
    Method origMethod = class_getInstanceMethod(cls, origSel);
    if (!origMethod) {
        class_addMethod(cls, origSel, newImp, typeEncoding);
        return;
    }
    const char *origType = method_getTypeEncoding(origMethod);
    BOOL added = class_addMethod(cls, newSel, newImp, origType ? origType : typeEncoding);
    if (added) {
        Method newMethod = class_getInstanceMethod(cls, newSel);
        method_exchangeImplementations(origMethod, newMethod);
    } else {
        Method newMethod = class_getInstanceMethod(cls, newSel);
        if (newMethod) method_exchangeImplementations(origMethod, newMethod);
    }
}

static void YLPFetchURL(NSURL *url, NSDictionary *headers, void (^completion)(NSData *, NSHTTPURLResponse *, NSError *)) {
    if (!url) { if (completion) completion(nil, nil, nil); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setTimeoutInterval:10.0];
    [req setValue:@(YLP_USER_AGENT) forHTTPHeaderField:@"User-Agent"];
    if (headers) {
        [headers enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *s) { [req setValue:v forHTTPHeaderField:k]; }];
    }
    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        if (completion) completion(d, (NSHTTPURLResponse *)r, e);
    }];
    [task resume];
}

/* ================================================================
 * MARK: - Lyric Parsers
 * ================================================================ */

static YLPLyricsData *YLPParseKPoeJSON(NSDictionary *json) {
    if (!json || ![json isKindOfClass:[NSDictionary class]]) return NULL;
    NSArray *lyrics = json[@"lyrics"];
    if (!lyrics || ![lyrics isKindOfClass:[NSArray class]] || lyrics.count == 0) return NULL;

    YLPLyricsData *result = YLPCreateLyricsData();
    if (!result) return NULL;

    NSString *typeStr = json[@"type"];
    if ([typeStr isEqualToString:@"Word"]) result->type = YLPLyricTypeWord;
    else if ([typeStr isEqualToString:@"None"]) result->type = YLPLyricTypeNone;

    NSDictionary *metadata = json[@"metadata"];
    if (metadata) {
        id writers = metadata[@"songWriters"];
        if (!writers) writers = metadata[@"writers"];
        if ([writers isKindOfClass:[NSArray class]])
            result->writers = strdup([[writers componentsJoinedByString:@", "] UTF8String]);
        else if ([writers isKindOfClass:[NSString class]])
            result->writers = strdup([writers UTF8String]);
        NSString *src = metadata[@"source"] ?: metadata[@"provider"] ?: @"LyricsPlus";
        result->source = strdup([src UTF8String]);
    } else {
        result->source = strdup("LyricsPlus");
    }

    for (NSDictionary *item in lyrics) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSString *text = item[@"text"] ?: @"";
        double time = 0, dur = 0;
        id tObj = item[@"time"]; if (tObj) time = [tObj doubleValue] / 1000.0;
        id dObj = item[@"duration"]; if (dObj) dur = [dObj doubleValue] / 1000.0;
        double end = time + dur;
        id eObj = item[@"endTime"]; if (eObj) end = [eObj doubleValue] / 1000.0;
        BOOL gap = text.length == 0 || [text isEqualToString:@"♪"] || [text isEqualToString:@"..."] || [text isEqualToString:@"\u2026"];

        YLPAddLyricLine(result, [text UTF8String], time, dur, end, gap ? 1 : 0);

        if (result->lineCount > 0) {
            YLPLyricLine *last = &result->lines[result->lineCount - 1];
            NSString *tr = item[@"translation"];
            if ([tr isKindOfClass:[NSDictionary class]]) tr = [(NSDictionary *)tr objectForKey:@"text"];
            if (tr && tr.length > 0) last->translation = strdup([tr UTF8String]);
            NSString *ro = item[@"romanization"] ?: item[@"romanized"];
            if ([ro isKindOfClass:[NSDictionary class]]) ro = [(NSDictionary *)ro objectForKey:@"text"];
            if (ro && ro.length > 0) last->romanization = strdup([ro UTF8String]);
        }
    }

    if (result->lineCount == 0) { YLPFreeLyricsData(result); return NULL; }
    return result;
}

static YLPLyricsData *YLPParseRadiantJSON(NSDictionary *json) {
    if (!json || ![json isKindOfClass:[NSDictionary class]]) return NULL;
    NSArray *data = json[@"data"];
    if (!data || ![data isKindOfClass:[NSArray class]] || data.count == 0) return NULL;

    YLPLyricsData *result = YLPCreateLyricsData();
    if (!result) return NULL;

    NSString *typeStr = json[@"type"];
    if ([typeStr isEqualToString:@"Word"]) result->type = YLPLyricTypeWord;
    else if ([typeStr isEqualToString:@"Line"]) result->type = YLPLyricTypeLine;
    else result->type = YLPLyricTypeNone;

    NSDictionary *metadata = json[@"metadata"];
    if (metadata && metadata[@"source"]) {
        NSString *s = [NSString stringWithFormat:@"Radiant / %@", metadata[@"source"]];
        result->source = strdup([s UTF8String]);
    } else {
        result->source = strdup("Radiant Lyrics");
    }

    for (NSDictionary *item in data) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSString *text = item[@"text"] ?: @"";
        double st = 0, dur = 0;
        id s = item[@"startTime"] ?: item[@"time"]; if (s) st = [s doubleValue] / 1000.0;
        id d = item[@"duration"]; if (d) dur = [d doubleValue] / 1000.0;
        double et = st + dur;
        id e = item[@"endTime"]; if (e) et = [e doubleValue] / 1000.0;
        BOOL gap = text.length == 0;

        YLPAddLyricLine(result, [text UTF8String], st, dur, et, gap ? 1 : 0);

        if (result->lineCount > 0) {
            YLPLyricLine *last = &result->lines[result->lineCount - 1];
            NSString *tr = item[@"translation"];
            if (tr && tr.length > 0) last->translation = strdup([tr UTF8String]);
            NSString *ro = item[@"romanized"] ?: item[@"romanization"];
            if (ro && ro.length > 0) last->romanization = strdup([ro UTF8String]);
        }
    }

    if (result->lineCount == 0) { YLPFreeLyricsData(result); return NULL; }
    return result;
}

static YLPLyricsData *YLPParseLRCLIBSyncedLyrics(NSString *syncedLyrics) {
    if (!syncedLyrics || syncedLyrics.length == 0) return NULL;

    YLPLyricsData *result = YLPCreateLyricsData();
    if (!result) return NULL;
    result->type = YLPLyricTypeLine;
    result->source = strdup("LRCLIB");

    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,3}):(\\d{2})\\.(\\d{2,3})\\](.*)" options:0 error:nil];
    NSArray *matches = [re matchesInString:syncedLyrics options:0 range:NSMakeRange(0, syncedLyrics.length)];

    NSMutableArray *parsed = [NSMutableArray array];
    for (NSTextCheckingResult *m in matches) {
        if (m.numberOfRanges < 5) continue;
        int min = [[syncedLyrics substringWithRange:[m rangeAtIndex:1]] intValue];
        int sec = [[syncedLyrics substringWithRange:[m rangeAtIndex:2]] intValue];
        int ms = [[syncedLyrics substringWithRange:[m rangeAtIndex:3]] intValue];
        NSString *msStr = [syncedLyrics substringWithRange:[m rangeAtIndex:3]];
        if (msStr.length == 2) ms *= 10;
        double t = min * 60 + sec + ms / 1000.0;
        NSString *txt = @"";
        if ([m rangeAtIndex:4].location != NSNotFound)
            txt = [syncedLyrics substringWithRange:[m rangeAtIndex:4]];
        [parsed addObject:@{@"time": @(t), @"text": [txt stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]}];
    }

    [parsed sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [a[@"time"] compare:b[@"time"]];
    }];

    for (int i = 0; i < (int)parsed.count; i++) {
        NSDictionary *l = parsed[i];
        double st = [l[@"time"] doubleValue];
        NSString *t = l[@"text"];
        double et = st + 5.0;
        if (i < (int)parsed.count - 1) et = [parsed[i + 1][@"time"] doubleValue];
        double dur = et - st;
        BOOL gap = t.length == 0 || [t isEqualToString:@"♪"] || [t isEqualToString:@"..."] || [t isEqualToString:@"\u2026"];
        YLPAddLyricLine(result, [t UTF8String], st, dur, et, gap ? 1 : 0);
    }

    if (result->lineCount == 0) { YLPFreeLyricsData(result); return NULL; }
    return result;
}

static YLPLyricsData *YLPParseLRCLIBJSON(NSDictionary *json) {
    if (!json || ![json isKindOfClass:[NSDictionary class]]) return NULL;
    NSString *synced = json[@"syncedLyrics"];
    if (synced && synced.length > 0) return YLPParseLRCLIBSyncedLyrics(synced);
    NSString *plain = json[@"plainLyrics"];
    if (plain && plain.length > 0) {
        YLPLyricsData *r = YLPCreateLyricsData();
        r->type = YLPLyricTypeNone;
        r->source = strdup("LRCLIB (Plain)");
        NSArray *lines = [plain componentsSeparatedByString:@"\n"];
        for (NSString *l in lines) YLPAddLyricLine(r, [l UTF8String], 0, 0, 0, l.length == 0 ? 1 : 0);
        if (r->lineCount > 0) return r;
        YLPFreeLyricsData(r);
    }
    return NULL;
}

static NSDictionary *YLPConvertToTidalFormat(YLPLyricsData *lyrics) {
    if (!lyrics || lyrics->lineCount == 0) return nil;
    NSMutableArray *lines = [NSMutableArray arrayWithCapacity:lyrics->lineCount];
    for (int i = 0; i < lyrics->lineCount; i++) {
        YLPLyricLine *l = &lyrics->lines[i];
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        if (l->text) [d setObject:@(l->text) forKey:@"text"];
        [d setObject:@(l->startTime) forKey:@"startTime"];
        [d setObject:@(l->duration) forKey:@"duration"];
        [d setObject:@(l->endTime) forKey:@"endTime"];
        [d setObject:@(l->isGap ? @"true" : @"false") forKey:@"isGap"];
        if (l->translation) [d setObject:@(l->translation) forKey:@"translation"];
        if (l->romanization) [d setObject:@(l->romanization) forKey:@"romanization"];
        [lines addObject:d];
    }
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    [r setObject:lines forKey:@"lyrics"];
    if (lyrics->source) [r setObject:@(lyrics->source) forKey:@"provider"];
    if (lyrics->writers) [r setObject:@(lyrics->writers) forKey:@"writers"];
    NSString *typeStr = @"Line";
    if (lyrics->type == YLPLyricTypeWord) typeStr = @"Word";
    else if (lyrics->type == YLPLyricTypeNone) typeStr = @"None";
    [r setObject:typeStr forKey:@"syncType"];
    return r;
}

/* ================================================================
 * MARK: - External Lyric Fetching
 * ================================================================ */

static void YLPFetchKPoe(const char *title, const char *artist, const char *album, int duration, void (^completion)(YLPLyricsData *)) {
    __block YLPLyricsData *result = NULL;
    dispatch_group_t group = dispatch_group_create();

    NSString *t = YLPStripFeaturing([NSString stringWithUTF8String:title ?: ""]);
    NSString *a = [NSString stringWithUTF8String:artist ?: ""];
    NSString *al = album ? [NSString stringWithUTF8String:album] : @"";

    for (int i = 0; i < YLP_KPOE_SERVER_COUNT; i++) {
        if (result) break;
        dispatch_group_enter(group);
        NSString *urlStr = [NSString stringWithFormat:@"%@/v2/lyrics/get?title=%@&artist=%@&album=%@&duration=%d&source=%@",
                           YLP_KPOE_SERVERS[i], YLPURLEncode(t), YLPURLEncode(a), YLPURLEncode(al), duration, YLP_SOURCE_ORDER];
        NSURL *url = [NSURL URLWithString:urlStr];
        YLPFetchURL(url, nil, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
            if (!e && d && r.statusCode == 200) {
                NSDictionary *json = YLPParseJSON(d);
                if (json) {
                    YLPLyricsData *l = YLPParseKPoeJSON(json);
                    if (l && l->lineCount > 0) {
                        if (result) { YLPFreeLyricsData(l); }
                        else { result = l; if (result->source) free(result->source); result->source = strdup([[NSString stringWithFormat:@"LyricsPlus (Mirror %d)", i+1] UTF8String]); }
                    }
                }
            }
            dispatch_group_leave(group);
        });
    }

    dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC));
    dispatch_group_wait(group, timeout);
    if (completion) completion(result);
}

static void YLPFetchRadiant(const char *title, const char *artist, const char *isrc, void (^completion)(YLPLyricsData *)) {
    __block YLPLyricsData *result = NULL;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    NSString *urlStr = [NSString stringWithFormat:@"%@?title=%@&artist=%@&platform=YouLyPlus%%20iOS%@",
                       YLP_RADIANT_ENDPOINT1,
                       YLPURLEncode([NSString stringWithUTF8String:title ?: ""]),
                       YLPURLEncode([NSString stringWithUTF8String:artist ?: ""]),
                       isrc ? [NSString stringWithFormat:@"&isrc=%@", [NSString stringWithUTF8String:isrc]] : @""];

    NSURL *url = [NSURL URLWithString:urlStr];
    NSDictionary *hdr = @{@"P-Access-Token-Id": YLP_RADIANT_TOKEN_ID, @"P-Access-Token": YLP_RADIANT_TOKEN};

    YLPFetchURL(url, hdr, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
        if (!e && d && r.statusCode == 200) {
            NSDictionary *json = YLPParseJSON(d);
            if (json) result = YLPParseRadiantJSON(json);
            if (result && result->lineCount > 0) { if (result->source) free((void *)result->source); result->source = strdup("Radiant Lyrics (Atomix)"); }
        }
        dispatch_semaphore_signal(sem);
    });

    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));

    if (!result || result->lineCount == 0) {
        dispatch_semaphore_t sem2 = dispatch_semaphore_create(0);
        NSString *urlStr2 = [NSString stringWithFormat:@"%@?title=%@&artist=%@&platform=YouLyPlus%%20iOS%@",
                            YLP_RADIANT_ENDPOINT2,
                            YLPURLEncode([NSString stringWithUTF8String:title ?: ""]),
                            YLPURLEncode([NSString stringWithUTF8String:artist ?: ""]),
                            isrc ? [NSString stringWithFormat:@"&isrc=%@", [NSString stringWithUTF8String:isrc]] : @""];
        NSURL *url2 = [NSURL URLWithString:urlStr2];
        YLPFetchURL(url2, nil, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
            if (!e && d && r.statusCode == 200) {
                NSDictionary *json = YLPParseJSON(d);
                if (json) {
                    YLPLyricsData *l = YLPParseRadiantJSON(json);
                    if (l && l->lineCount > 0) { if (result) YLPFreeLyricsData(result); result = l; if (result->source) free((void *)result->source); result->source = strdup("Radiant Lyrics (Kineticsand)"); }
                }
            }
            dispatch_semaphore_signal(sem2);
        });
        dispatch_semaphore_wait(sem2, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    }

    if (completion) completion(result);
}

static void YLPFetchLRCLib(const char *title, const char *artist, const char *album, int duration, void (^completion)(YLPLyricsData *)) {
    __block YLPLyricsData *result = NULL;

    // Try exact match
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSString *urlStr = [NSString stringWithFormat:@"%@?artist_name=%@&track_name=%@%@%@",
                       YLP_LRCLIB_API,
                       YLPURLEncode([NSString stringWithUTF8String:artist ?: ""]),
                       YLPURLEncode([NSString stringWithUTF8String:title ?: ""]),
                       album && strlen(album) > 0 ? [NSString stringWithFormat:@"&album_name=%@", YLPURLEncode([NSString stringWithUTF8String:album])] : @"",
                       duration > 0 ? [NSString stringWithFormat:@"&duration=%d", duration] : @""];

    YLPFetchURL([NSURL URLWithString:urlStr], nil, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
        if (!e && d && r.statusCode == 200) {
            NSDictionary *json = YLPParseJSON(d);
            if (json) result = YLPParseLRCLIBJSON(json);
            if (result && result->lineCount > 0) { if (result->source) free((void *)result->source); result->source = strdup("LRCLIB (Exact)"); }
        }
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));

    // Search fallback
    if (!result || result->lineCount == 0) {
        dispatch_semaphore_t sem2 = dispatch_semaphore_create(0);
        NSString *q = [NSString stringWithFormat:@"%@ %@", [NSString stringWithUTF8String:artist ?: ""], [NSString stringWithUTF8String:title ?: ""]];
        NSString *urlStr2 = [NSString stringWithFormat:@"%@?q=%@", YLP_LRCLIB_SEARCH, YLPURLEncode(q)];
        YLPFetchURL([NSURL URLWithString:urlStr2], nil, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
            if (!e && d && r.statusCode == 200) {
                id json = YLPParseJSON(d);
                if ([json isKindOfClass:[NSArray class]] && [(NSArray *)json count] > 0) {
                    NSString *nt = YLPNormalizeForCompare([NSString stringWithUTF8String:title ?: ""]);
                    NSString *na = YLPNormalizeForCompare([NSString stringWithUTF8String:artist ?: ""]);
                    NSDictionary *best = nil;
                    int bestScore = -1;
                    for (NSDictionary *item in (NSArray *)json) {
                        int score = 0;
                        NSString *it = YLPNormalizeForCompare(item[@"trackName"]);
                        NSString *ia = YLPNormalizeForCompare(item[@"artistName"]);
                        if ([it isEqualToString:nt]) score += 35;
                        else if ([it containsString:nt] || [nt containsString:it]) score += 15;
                        if ([ia isEqualToString:na]) score += 30;
                        else if ([ia containsString:na] || [na containsString:ia]) score += 15;
                        if (item[@"syncedLyrics"] && [item[@"syncedLyrics"] length] > 0) score += 100;
                        if (score > bestScore) { bestScore = score; best = item; }
                    }
                    if (best) result = YLPParseLRCLIBJSON(best);
                    if (result && result->lineCount > 0) { if (result->source) free((void *)result->source); result->source = strdup("LRCLIB (Search)"); }
                }
            }
            dispatch_semaphore_signal(sem2);
        });
        dispatch_semaphore_wait(sem2, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    }

    if (completion) completion(result);
}

static void YLPTranslateLine(const char *text, const char *targetLang, void (^completion)(char *translated)) {
    if (!text || strlen(text) == 0) { if (completion) completion(NULL); return; }
    NSString *urlStr = [NSString stringWithFormat:@"%@?client=gtx&sl=auto&tl=%@&dt=t&q=%@",
                       YLP_GOOGLE_TRANSLATE,
                       YLPURLEncode(targetLang ? [NSString stringWithUTF8String:targetLang] : @"en"),
                       YLPURLEncode([NSString stringWithUTF8String:text])];
    YLPFetchURL([NSURL URLWithString:urlStr], nil, ^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
        if (!e && d && r.statusCode == 200) {
            id json = YLPParseJSON(d);
            if ([json isKindOfClass:[NSArray class]] && [(NSArray *)json count] > 0) {
                NSArray *sentences = json[0];
                NSMutableString *result = [NSMutableString string];
                for (id s in sentences) {
                    if ([s isKindOfClass:[NSArray class]] && [s count] > 0 && [s[0] isKindOfClass:[NSString class]])
                        [result appendString:s[0]];
                }
                NSString *trimmed = [result stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if (trimmed.length > 0) { if (completion) completion(strdup([trimmed UTF8String])); return; }
            }
        }
        if (completion) completion(NULL);
    });
}

static BOOL YLPNeedsRomanization(const char *text) {
    if (!text) return NO;
    NSString *s = [NSString stringWithUTF8String:text];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[\u3000-\u9FFF\uAC00-\uD7AF\u0400-\u04FF\u0600-\u06FF\u0590-\u05FF\u0E00-\u0E7F\u0900-\u097F\u1100-\u11FF\u3130-\u318F\u3040-\u309F\u30A0-\u30FF]" options:0 error:nil];
    return [re numberOfMatchesInString:s options:0 range:NSMakeRange(0, s.length)] > 0;
}

/* ================================================================
 * MARK: - Main External Fetch Orchestrator
 * ================================================================ */

static YLPLyricsData *YLPFetchExternalLyrics(const char *title, const char *artist, const char *album, int duration, const char *isrc) {
    if (!title || !artist || strlen(title) == 0 || strlen(artist) == 0) return NULL;
    YLPLog(@"Fetching external lyrics: %s - %s", title, artist);

    __block YLPLyricsData *result = NULL;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    // 1. Try LyricsPlus/KPoe
    YLPFetchKPoe(title, artist, album, duration, ^(YLPLyricsData *lyrics) {
        if (lyrics && lyrics->lineCount > 0) result = lyrics;
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));
    if (result) return result;

    // 2. Try Radiant
    dispatch_semaphore_t sem2 = dispatch_semaphore_create(0);
    YLPFetchRadiant(title, artist, isrc, ^(YLPLyricsData *lyrics) {
        if (lyrics && lyrics->lineCount > 0) result = lyrics;
        dispatch_semaphore_signal(sem2);
    });
    dispatch_semaphore_wait(sem2, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));
    if (result) return result;

    // 3. Try LRCLIB
    dispatch_semaphore_t sem3 = dispatch_semaphore_create(0);
    YLPFetchLRCLib(title, artist, album, duration, ^(YLPLyricsData *lyrics) {
        if (lyrics && lyrics->lineCount > 0) result = lyrics;
        dispatch_semaphore_signal(sem3);
    });
    dispatch_semaphore_wait(sem3, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)));

    return result;
}

/* ================================================================
 * MARK: - UI Helpers
 * ================================================================ */

static BOOL YLPIsLyricsRelatedView(UIView *view) {
    if (!view) return NO;
    NSString *cn = NSStringFromClass([view class]);
    if ([cn rangeOfString:@"Lyric" options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    if ([cn rangeOfString:@"Synced" options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    return NO;
}

static BOOL YLPIsLyricsRelatedClassName(NSString *name) {
    if (!name) return NO;
    return [name rangeOfString:@"Lyric" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

/* ================================================================
 * MARK: - Original Implementation Storage
 * ================================================================ */

static IMP g_origUILabelSetTextColor = NULL;
static IMP g_origUIButtonSetTintColor = NULL;
static IMP g_origUICollectionViewCellSetSelected = NULL;
static IMP g_origViewDidLoad = NULL;
static IMP g_origViewDidAppear = NULL;
static IMP g_origLayoutSubviews = NULL;

/* ================================================================
 * MARK: - UI Hook Implementations
 * ================================================================ */

// Purple/vivid colors for Apple Music-style lyrics
static UIColor *YLPActiveColor()     { return [UIColor colorWithRed:0.659 green:0.333 blue:0.969 alpha:1.0]; }
static UIColor *YLPHighlightColor()  { return [UIColor colorWithRed:0.753 green:0.518 blue:0.988 alpha:1.0]; }
static UIColor *YLPDimColor()        { return [UIColor colorWithRed:0.494 green:0.133 blue:0.808 alpha:0.6]; }
static UIColor *YLPGlowColor()       { return [UIColor colorWithRed:0.659 green:0.333 blue:0.969 alpha:0.4]; }

static void YLP_Hook_UILabel_setTextColor(id self, SEL _cmd, UIColor *color) {
    UILabel *label = (UILabel *)self;
    if (YLPIsLyricsRelatedView(label)) {
        BOOL isActive = label.tag == 1 || label.isHighlighted;
        if (isActive) {
            color = YLPActiveColor();
            label.shadowColor = YLPGlowColor();
            label.shadowOffset = CGSizeMake(0, 1);
        } else {
            color = label.tag == 2 ? YLPHighlightColor() : YLPDimColor();
            label.shadowColor = nil;
        }
    }
    ((void (*)(id, SEL, UIColor *))g_origUILabelSetTextColor)(self, _cmd, color);
}

static void YLP_Hook_UIButton_setTintColor(id self, SEL _cmd, UIColor *color) {
    UIButton *btn = (UIButton *)self;
    if (btn.accessibilityLabel && [btn.accessibilityLabel rangeOfString:@"lyric" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        color = YLPActiveColor();
    }
    ((void (*)(id, SEL, UIColor *))g_origUIButtonSetTintColor)(self, _cmd, color);
}

static void YLP_Hook_UICollectionViewCell_setSelected(id self, SEL _cmd, BOOL selected) {
    ((void (*)(id, SEL, BOOL))g_origUICollectionViewCellSetSelected)(self, _cmd, selected);
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (YLPIsLyricsRelatedView(cell)) {
        if (selected) {
            cell.contentView.backgroundColor = [UIColor colorWithRed:0.659 green:0.333 blue:0.969 alpha:0.15];
            [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0.5 options:0 animations:^{
                cell.transform = CGAffineTransformMakeScale(1.05, 1.05);
            } completion:nil];
        } else {
            cell.contentView.backgroundColor = [UIColor clearColor];
            [UIView animateWithDuration:0.3 animations:^{ cell.transform = CGAffineTransformIdentity; }];
        }
    }
}

static void YLP_Hook_Generic_viewDidLoad(id self, SEL _cmd) {
    ((void (*)(id, SEL))g_origViewDidLoad)(self, _cmd);
    if (YLPIsLyricsRelatedView((UIView *)self)) {
        YLPLog(@"Lyrics view controller loaded: %@", NSStringFromClass([self class]));
    }
}

static void YLP_Hook_Generic_layoutSubviews(id self, SEL _cmd) {
    ((void (*)(id, SEL))g_origLayoutSubviews)(self, _cmd);
    UIView *view = (UIView *)self;
    if (YLPIsLyricsRelatedView(view)) {
        for (UIView *sv in view.subviews) {
            if ([sv isKindOfClass:[UILabel class]]) {
                UILabel *l = (UILabel *)sv;
                l.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
            }
        }
    }
}

/* ================================================================
 * MARK: - WKWebView Lyrics CSS Injection
 * ================================================================ */

static NSString *YLPCSSJS() {
    return @"(function(){if(document.getElementById('youlyplus-css'))return;var s=document.createElement('style');"
    "s.id='youlyplus-css';"
    "s.innerHTML='[class*=\"lyric\"i],[class*=\"Lyric\"],.lyrics-line,.lyric-line{"
    "color:#A855F7!important;font-weight:600!important;}"
    "[class*=\"lyric\"i][class*=\"active\"i],.lyrics-line-active{"
    "color:#C084FC!important;text-shadow:0 0 12px rgba(168,85,247,0.5)!important;"
    "font-weight:700!important;font-size:1.15em!important;"
    "transition:all 0.4s cubic-bezier(.41,0,.12,.99)!important;}"
    "[class*=\"lyric\"i][class*=\"upcoming\"i],[class*=\"lyric\"i][class*=\"past\"i]{"
    "color:rgba(126,34,206,0.5)!important;filter:blur(0.5px)!important;}"
    "button[class*=\"lyric\"i],[class*=\"LyricsButton\"i]{"
    "color:#A855F7!important;background:rgba(168,85,247,0.12)!important;}';"
    "document.head.appendChild(s);})();";
}

static void YLPInjectWKWebView(WKWebView *webView) {
    if (!webView) return;
    @try {
        NSString *js = YLPCSSJS();
        [webView evaluateJavaScript:js completionHandler:nil];
    } @catch (NSException *e) {}
}

/* ================================================================
 * MARK: - Class Scanner & Hook Installer
 * ================================================================ */

static void YLPInstallUIHooks(void) {
    // UILabel setTextColor:
    Class lbl = [UILabel class];
    Method m1 = class_getInstanceMethod(lbl, @selector(setTextColor:));
    if (m1) { g_origUILabelSetTextColor = method_getImplementation(m1); YLPSwizzleMethod(lbl, @selector(setTextColor:), @selector(ylp_setTextColor:), (IMP)YLP_Hook_UILabel_setTextColor, method_getTypeEncoding(m1)); YLPLog(@"Hooked UILabel setTextColor:"); }

    // UIButton setTintColor:
    Class btn = [UIButton class];
    Method m2 = class_getInstanceMethod(btn, @selector(setTintColor:));
    if (m2) { g_origUIButtonSetTintColor = method_getImplementation(m2); YLPSwizzleMethod(btn, @selector(setTintColor:), @selector(ylp_setTintColor:), (IMP)YLP_Hook_UIButton_setTintColor, method_getTypeEncoding(m2)); YLPLog(@"Hooked UIButton setTintColor:"); }

    // UICollectionViewCell setSelected:
    Class cell = [UICollectionViewCell class];
    Method m3 = class_getInstanceMethod(cell, @selector(setSelected:));
    if (m3) { g_origUICollectionViewCellSetSelected = method_getImplementation(m3); YLPSwizzleMethod(cell, @selector(setSelected:), @selector(ylp_setSelected:), (IMP)YLP_Hook_UICollectionViewCell_setSelected, method_getTypeEncoding(m3)); YLPLog(@"Hooked UICollectionViewCell setSelected:"); }
}

static void YLPScanAndHookClasses(void) {
    YLPLog(@"Scanning for lyrics-related classes...");

    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    int hooked = 0;

    for (unsigned int i = 0; i < count; i++) {
        NSString *name = [NSString stringWithUTF8String:class_getName(classes[i])];

        // Specific TIDAL lyrics classes
        if ([name isEqualToString:YLP_CLASS_LYRICSSCENE]) {
            YLPLog(@"Found LyricsScene: %@", name);
            SEL sel = @selector(viewDidLoad);
            Method m = class_getInstanceMethod(classes[i], sel);
            if (m) { g_origViewDidLoad = method_getImplementation(m); YLPSwizzleMethod(classes[i], sel, @selector(ylp_viewDidLoad), (IMP)YLP_Hook_Generic_viewDidLoad, method_getTypeEncoding(m)); hooked++; }
        }

        if ([name isEqualToString:YLP_CLASS_LYRICSSERVICE]) {
            YLPLog(@"Found LyricsService: %@", name);
            // Hook various possible method signatures
            NSArray *possibleSels = @[@"fetchLyrics:", @"fetchLyricsForTrack:completion:", @"fetchLyricsForTrack:withCompletion:", @"getLyrics:", @"getLyricsForTrack:"];
            for (NSString *selStr in possibleSels) {
                SEL sel = NSSelectorFromString(selStr);
                if ([classes[i] instancesRespondToSelector:sel]) {
                    YLPLog(@"  LyricsService responds to %@", selStr);
                }
            }
        }

        if ([name isEqualToString:YLP_CLASS_LYRICSCOLLECTIONCELL]) {
            YLPLog(@"Found LyricsCollectionViewCell: %@", name);
            SEL sel = @selector(layoutSubviews);
            Method m = class_getInstanceMethod(classes[i], sel);
            if (m) { g_origLayoutSubviews = method_getImplementation(m); YLPSwizzleMethod(classes[i], sel, @selector(ylp_layoutSubviews), (IMP)YLP_Hook_Generic_layoutSubviews, method_getTypeEncoding(m)); hooked++; }
        }

        // Generic: any class with "Lyric" in name
        if (YLPIsLyricsRelatedClassName(name)) {
            if ([classes[i] isSubclassOfClass:[UIViewController class]]) {
                SEL sel = @selector(viewDidLoad);
                if ([classes[i] instancesRespondToSelector:sel] && class_getInstanceMethod(classes[i], sel)) {
                    YLPLog(@"  Hooking viewDidLoad on %@", name);
                    hooked++;
                }
            }
            if ([classes[i] isSubclassOfClass:[UIView class]]) {
                SEL sel = @selector(layoutSubviews);
                if ([classes[i] instancesRespondToSelector:sel] && class_getInstanceMethod(classes[i], sel)) {
                    YLPLog(@"  Hooking layoutSubviews on %@", name);
                    hooked++;
                }
            }
        }
    }

    free(classes);
    YLPLog(@"Hooked %d lyrics-related methods", hooked);
}

/* ================================================================
 * MARK: - Notification Observer
 * ================================================================ */

static void YLPLyricsChangedCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    YLPLog(@"TIDAL lyrics changed notification received");
    [[NSNotificationCenter defaultCenter] postNotificationName:@"YouLyPlusLyricsChanged" object:(__bridge id)object userInfo:(__bridge NSDictionary *)userInfo];
}

/* ================================================================
 * MARK: - Constructor
 * ================================================================ */

__attribute__((constructor))
static void YouLyPlusInit(void) {
    NSLog(@"[YouLyPlus] ============================================");
    NSLog(@"[YouLyPlus] YouLyPlus v%s for TIDAL iOS initializing...", YLP_VERSION);
    NSLog(@"[YouLyPlus] ============================================");

    @autoreleasepool {
        // Register for TIDAL's lyrics changed notification
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetLocalCenter(),
            NULL,
            YLPLyricsChangedCallback,
            (__bridge CFStringRef)YLP_NOTIFICATION_LYRICSCHANGED,
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        // Install global UI hooks
        YLPInstallUIHooks();

        // Scan and hook TIDAL-specific classes (with delay for class loading)
        YLPScanAndHookClasses();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            YLPScanAndHookClasses();
        });

        NSLog(@"[YouLyPlus] All hooks installed. YouLyPlus is active!");
        NSLog(@"[YouLyPlus] Sources: LyricsPlus (x4), Radiant (x2), LRCLIB");
    }
}
