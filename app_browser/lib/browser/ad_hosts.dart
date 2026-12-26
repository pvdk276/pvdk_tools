/// Máy chủ quảng cáo / theo dõi, dùng cho bản Windows. Android có bản riêng trong TvWeb.kt: sửa một nơi thì sửa cả hai.
/// Không gồm imasdk.googleapis.com: thiếu nó nhiều trình phát không chạy.
const adHosts = '''
  doubleclick.net googlesyndication.com googleadservices.com adservice.google.com googletagservices.com
  amazon-adsystem.com adnxs.com adsrvr.org rubiconproject.com pubmatic.com openx.net
  criteo.com criteo.net casalemedia.com smartadserver.com taboola.com outbrain.com mgid.com adskeeper.com
  revcontent.com media.net teads.tv sharethrough.com yieldmo.com contextweb.com bidswitch.net 3lift.com
  adform.net adcolony.com applovin.com unityads.unity3d.com
  propellerads.com propellerclick.com propu.sh onclickads.net onclickalgo.com onclkds.com onclicka.com
  popads.net popcash.net popmyads.com popunder.net poptm.com adsterra.com adsterratech.com
  profitabledisplaynetwork.com highperformanceformat.com highrevenuenetwork.com effectivegatecpm.com
  profitablegatecpm.com exoclick.com exosrv.com exdynsrv.com magsrv.com realsrv.com juicyads.com
  trafficjunky.net trafficjunky.com trafficstars.com tsyndicate.com clickadu.com clickaine.com hilltopads.net
  hilltopads.com adcash.com ad-maven.com admaven.com bidvertiser.com yllix.com adf.ly zeroredirect1.com
  monetag.com evadav.com richpush.co galaksion.com plugrush.com ero-advertising.com
  adnium.com admixer.net adspyglass.com a-ads.com coinzillatag.com coinzilla.io bitmedia.io
  adtng.com clickdaly.com mybid.io rtmark.net
  admicro.vn admicro.com adtima.vn adtimaserver.vn eclick.vn ants.vn anymind360.com blueseed.tv innity.com
  innity.net ambientplatform.vn novanet.vn adnetwork.vn urekamedia.com
''';

const trackerHosts = '''
  google-analytics.com googletagmanager.com scorecardresearch.com quantserve.com moatads.com pushwoosh.com
  onesignal.com dtscout.com dtscdn.com histats.com hotjar.com clarity.ms mixpanel.com segment.io segment.com
  chartbeat.com chartbeat.net connect.facebook.net analytics.tiktok.com mc.yandex.ru newrelic.com nr-data.net
  crwdcntrl.net bluekai.com demdex.net krxd.net
''';
