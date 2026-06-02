/*
 *  YouLyPlus for TIDAL iOS
 *  Brings YouLy+ lyrics functionality to TIDAL's iOS app
 *  Inspired by the YouLy+ userscript for TIDAL Web Player
 */

#ifndef YOULYPLUS_H
#define YOULYPLUS_H

#import <objc/runtime.h>
#import <objc/message.h>
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

/* ================================================================
 * MARK: - Configuration
 * ================================================================ */

#define YLP_VERSION "4.3.0-ios"
#define YLP_USER_AGENT "YouLyPlus-iOS/4.3.0"
#define YLP_BUNDLE_ID "com.aspiro.TIDAL"

// External lyrics API endpoints (mirrors from userscript)
#define YLP_LYRICPLUS_BINIMUM    "https://lyricsplus.binimum.org"
#define YLP_LYRICPLUS_SEVEN      "https://lyricsplus-seven.vercel.app"
#define YLP_LYRICPLUS_WORKERS    "https://lyricsplus.prjktla.workers.dev"
#define YLP_LYRICPLUS_BACKEND    "https://lyrics-plus-backend.vercel.app"
#define YLP_LRCLIB_API           "https://lrclib.net/api/get"
#define YLP_LRCLIB_SEARCH        "https://lrclib.net/api/search"
#define YLP_RADIANT_ENDPOINT1    "https://api.atomix.one/rl-api"
#define YLP_RADIANT_ENDPOINT2    "https://rl-api.kineticsand.net/lyrics"
#define YLP_GOOGLE_TRANSLATE     "https://translate.googleapis.com/translate_a/single"
#define YLP_RADIANT_TOKEN_ID     "58hy4s86"
#define YLP_RADIANT_TOKEN        "xjehy2lfg5h5mjwotoxrcqugam"
#define YLP_RADIANT_PLATFORM     "YouLyPlus iOS"

// Source order preference
#define YLP_SOURCE_ORDER         "apple,lyricsplus,musixmatch,spotify,qq,deezer,musixmatch-word"

// TIDAL internal class names
#define YLP_CLASS_LYRICSSCENE             "_TtC4WiMP11LyricsScene"
#define YLP_CLASS_LYRICSSERVICE           "_TtC4WiMP13LyricsService"
#define YLP_CLASS_LYRICSCOLLECTIONCELL    "_TtC4WiMP24LyricsCollectionViewCell"
#define YLP_CLASS_LYRICSFOOTER            "_TtC4WiMP34LyricsFooterCollectionReusableView"
#define YLP_NOTIFICATION_LYRICSCHANGED    "WMPLyricsChangedNotification"

// Lyric line types
#define YLP_LYRIC_TYPE_LINE   0
#define YLP_LYRIC_TYPE_WORD   1
#define YLP_LYRIC_TYPE_NONE   2

// Log levels
#define YLP_LOG_ENABLED 1
#if YLP_LOG_ENABLED
  #define YLPLog(fmt, ...) NSLog(@"[YouLyPlus] " fmt, ##__VA_ARGS__)
#else
  #define YLPLog(...) do {} while(0)
#endif

/* ================================================================
 * MARK: - Data Structures
 * ================================================================ */

typedef struct {
    const char *text;
    double startTime;
    double duration;
    double endTime;
    int isGap;
    const char *translation;
    const char *romanization;
} YLPLyricLine;

typedef struct {
    const char *title;
    const char *artist;
    const char *album;
    int duration;
    const char *isrc;
    const char *coverUrl;
} YLPSongInfo;

typedef struct {
    int type; // YLP_LYRIC_TYPE_LINE, YLP_LYRIC_TYPE_WORD, YLP_LYRIC_TYPE_NONE
    YLPLyricLine *lines;
    int lineCount;
    const char *source;
    const char *writers;
    const char *provider;
    const char *syncType;
} YLPLyricsData;

/* ================================================================
 * MARK: - Utility Functions
 * ================================================================ */

#ifdef __cplusplus
extern "C" {
#endif

// Swizzling utilities
void YLPSwizzleMethod(Class cls, SEL origSel, SEL newSel, IMP newImp, const char *typeEncoding);
void YLPSwizzleClassMethod(Class cls, SEL origSel, SEL newSel, IMP newImp, const char *typeEncoding);

// String utilities
NSString *YLPStripFeaturing(NSString *title);
NSString *YLPNormalizeForCompare(NSString *str);
BOOL YLPLooksLikeBadTidalMetadata(NSString *title, NSString *artist);
BOOL YLPIsGenericTidalArtist(NSString *artist);
NSString *YLPURLEncode(NSString *str);

// JSON utilities
id YLPParseJSON(NSData *data);
NSData *YLPSerializeJSON(id obj);

// HTTP utilities
void YLPFetchURL(NSURL *url, NSDictionary *headers, void (^completion)(NSData *data, NSHTTPURLResponse *response, NSError *error));
void YLPPostURL(NSURL *url, NSDictionary *headers, NSData *body, void (^completion)(NSData *data, NSHTTPURLResponse *response, NSError *error));

// Song info extraction
YLPSongInfo *YLPCreateSongInfo(NSString *title, NSString *artist, NSString *album, int duration, NSString *isrc, NSString *coverUrl);
void YLPFreeSongInfo(YLPSongInfo *info);

// Lyrics data management
YLPLyricsData *YLPCreateLyricsData(void);
void YLPFreeLyricsData(YLPLyricsData *lyrics);
void YLPAddLyricLine(YLPLyricsData *lyrics, const char *text, double startTime, double duration, double endTime, int isGap);

// Memory management
void YLPFreeLyricsData(YLPLyricsData *lyrics);

#ifdef __cplusplus
}
#endif

#endif /* YOULYPLUS_H */
