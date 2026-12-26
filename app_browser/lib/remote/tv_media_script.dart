/// Chạy trong mọi khung của trang (kể cả trình phát nhúng từ trang khác), trước mã của trang.
/// Điện thoại chỉ dùng phần chặn quảng cáo.
/// Tìm video đang xem, báo trạng thái, nhận lệnh, phóng toàn màn hình và chặn cửa sổ quảng cáo.
/// Trao đổi với app qua `KPMedia` (WebViewCompat.addWebMessageListener). Phía Dart: tv_media.dart.
const tvMediaScript = r'''
(function(){
if(window.__kpm)return;try{Object.defineProperty(window,'__kpm',{value:1})}catch(e){return}
var id=Math.random().toString(36).slice(2),cfg={auto:false,block:0,full:true};
var vids=new Set(),done=new WeakMap(),had=false,sentAt=0,theater=null,leaving=false,wired=false;
var LOGIN=/(^|\.)(accounts\.google\.com|facebook\.com|appleid\.apple\.com|login\.microsoftonline\.com|login\.live\.com|zalo\.me|github\.com|twitter\.com|x\.com)$/i;

function wire(){if(wired||!window.KPMedia)return;wired=true;
  window.KPMedia.addEventListener('message',function(e){try{command(JSON.parse(e.data))}catch(x){}})}
function post(o){o.f=id;try{wire();window.KPMedia.postMessage(JSON.stringify(o))}catch(e){}}
function site(h){h=String(h).toLowerCase();if(/^[\d.]+$|:/.test(h))return h;var p=h.split('.'),n=p.length;
  return p.slice(-(n>2&&p[n-1].length===2&&/^(com|net|org|edu|gov|co|ac|info)$/.test(p[n-2])?3:2)).join('.')}

// ---- Theo dõi video ----
var EV=['loadedmetadata','durationchange','play','playing','pause','ended','seeked','ratechange','volumechange','timeupdate'];
function onEv(e){var v=e.target;if(!(v instanceof HTMLVideoElement))return;add(v);
  if(e.type==='timeupdate'){auto(v);if(Date.now()-sentAt>5000)send()}else{send();if(e.type==='playing')auto(v)}}
function add(v){if(vids.has(v))return;vids.add(v);
  // Video trong shadow DOM: sự kiện không ra tới document.
  if(v.getRootNode()!==document)EV.forEach(function(n){v.addEventListener(n,onEv)})}
EV.forEach(function(n){document.addEventListener(n,onEv,true)});
var play=HTMLMediaElement.prototype.play;
HTMLMediaElement.prototype.play=function(){try{if(this instanceof HTMLVideoElement)add(this)}catch(e){}return play.apply(this,arguments)};
function area(v){var r=v.getBoundingClientRect();return r.width*r.height}
function on(v){return !v.paused&&!v.ended}
function pick(){var best=null,top=0;vids.forEach(function(v){
  if(!v.isConnected){if(v.paused)vids.delete(v);return}
  var a=area(v);if(a<20000||!(v.duration>0))return;
  // Đang phát có tiếng > đang phát > to nhất: không chọn nhầm quảng cáo câm.
  var s=a+(on(v)?1e9:0)+(on(v)&&!v.muted&&v.volume>0?1e9:0);if(s>top){top=s;best=v}});return best}
function full(){return !!(document.fullscreenElement||theater)}

function subs(v){var yt=document.querySelector('.ytp-subtitles-button');
  if(yt&&yt.offsetParent)return {l:['Phụ đề'],i:yt.getAttribute('aria-pressed')==='true'?0:-1,yt:yt};
  var l=[],i=-1,t=[];for(var k=0;k<v.textTracks.length;k++){var x=v.textTracks[k];
    if(x.kind!=='subtitles'&&x.kind!=='captions')continue;if(x.mode==='showing')i=t.length;
    t.push(x);l.push(String(x.label||x.language||'Phụ đề '+(t.length)).slice(0,40))}
  return {l:l.slice(0,30),i:i,t:t}}
function send(){var v=pick();if(!v){if(had){had=false;post({t:'none'})}return}
  had=true;sentAt=Date.now();var s=subs(v);
  post({t:'media',play:on(v),pos:v.currentTime,dur:isFinite(v.duration)?v.duration:0,rate:v.playbackRate,
    area:Math.round(area(v)),loud:!v.muted&&v.volume>0,cc:s.l,ccOn:s.i,cin:full()})}

// ---- Toàn màn hình ----
function auto(v){if(!cfg.auto||full()||v.muted||!v.volume||!on(v)||v.currentTime<.2)return;
  if(!(v.duration>90)||v.getBoundingClientRect().width<280||done.get(v)===v.currentSrc||v!==pick())return;
  enter(v)}
function enter(v){done.set(v,v.currentSrc);if(full())return;
  var act=navigator.userActivation&&navigator.userActivation.isActive;
  if(!cfg.full||!act||!document.fullscreenEnabled)return cinema(v);
  // Nút của trình phát trước: nó tự sắp lại phụ đề và thanh điều khiển của mình.
  var c=box(v),b=c.querySelector('.ytp-fullscreen-button,.vjs-fullscreen-control,.jw-icon-fullscreen,[data-plyr="fullscreen"]');
  try{if(b)b.click();else{var p=c.requestFullscreen();if(p)p.catch(function(){})}}catch(e){}
  setTimeout(function(){if(!v.isConnected)return;if(!full())return cinema(v);
    // Trình phát đặt cứng kích thước: khung đã kín màn hình mà hình vẫn nhỏ.
    var r=v.getBoundingClientRect(),e=document.fullscreenElement;
    if(e&&e.contains(v)&&e!==v&&r.width<innerWidth*.8&&r.height<innerHeight*.8){
      theater={box:c,saved:[],fit:true};for(var p=v;p&&p!==e&&p!==c;p=up(p))set(p,FILL);set(v,{'object-fit':'contain'});send()}},700)}
function leave(){leaving=true;if(document.fullscreenElement)document.exitFullscreen().catch(function(){});
  restore();leaving=false;vids.forEach(function(v){done.set(v,v.currentSrc)});send()}
document.addEventListener('fullscreenchange',function(){
  if(!document.fullscreenElement&&theater&&theater.fit)restore();
  if(!document.fullscreenElement&&!leaving)vids.forEach(function(v){done.set(v,v.currentSrc)});send()});

function up(e){return e.parentElement||(e.getRootNode()||{}).host||null}
/** Khung ngoài cùng vừa khít video: giữ được phụ đề và nút của trình phát. */
function box(v){var r=v.getBoundingClientRect(),c=v;
  for(var p=up(v);p&&p!==document.body&&p!==document.documentElement;p=up(p)){
    var q=p.getBoundingClientRect();if(!q.width||!q.height)continue;
    if(q.width>r.width*1.12||q.height>r.height*1.2)break;c=p}
  return c}
var FILL={position:'absolute',inset:'0',width:'100%',height:'100%','max-width':'none','max-height':'none','min-width':'0',
  'min-height':'0',margin:'0',padding:'0',transform:'none'};
var FREE={transform:'none',filter:'none','backdrop-filter':'none',perspective:'none',contain:'none','will-change':'auto',
  'container-type':'normal','content-visibility':'visible','clip-path':'none','z-index':'2147483647'};
function set(e,o){for(var k in o){theater.saved.push([e,k,e.style.getPropertyValue(k),e.style.getPropertyPriority(k)]);
  e.style.setProperty(k,o[k],'important')}}
/** Phóng khung [c] kín trang mà không cần thao tác của người dùng; khung cha làm tương tự với iframe chứa nó. */
function fill(c){if(theater)return;theater={box:c,saved:[]};
  for(var p=up(c);p&&p!==document.documentElement;p=up(p))set(p,FREE);
  set(document.documentElement,{overflow:'hidden'});
  set(c,FILL);set(c,{position:'fixed','z-index':'2147483647',background:'#000',border:'0','border-radius':'0',opacity:'1'});
  if(window!==window.top)parent.postMessage({__kpm:1,on:true},'*');
  window.dispatchEvent(new Event('resize'))}
function cinema(v){if(theater)return;var c=box(v);fill(c);
  for(var p=v;p&&p!==c;p=up(p))set(p,FILL);
  set(v,{'object-fit':'contain'});send()}
function restore(){if(!theater)return;var s=theater.saved,fit=theater.fit;theater=null;
  for(var i=s.length-1;i>=0;i--){var x=s[i];if(x[2])x[0].style.setProperty(x[1],x[2],x[3]);else x[0].style.removeProperty(x[1])}
  if(window!==window.top&&!fit)parent.postMessage({__kpm:1,on:false},'*');
  window.dispatchEvent(new Event('resize'))}
window.addEventListener('message',function(e){if(!e.data||e.data.__kpm!==1)return;e.stopImmediatePropagation();
  if(!e.data.on){restore();return}
  var f=document.querySelectorAll('iframe');for(var i=0;i<f.length;i++)if(f[i].contentWindow===e.source){fill(f[i]);return}},true);

// ---- Lệnh ----
function command(m){
  if(m.c==='cfg'){cfg.auto=m.auto;cfg.block=m.block;cfg.full=m.full;hide();return}
  if(m.c==='leave'){leave();return}
  if(m.c==='pause'){vids.forEach(function(v){v.pause()});return}
  var v=pick();if(!v)return;
  var end=isFinite(v.duration)?v.duration:Infinity;
  if(m.c==='toggle'){if(on(v))v.pause();else{var p=v.play();if(p)p.catch(function(){})}}
  else if(m.c==='seek')v.currentTime=Math.min(end,Math.max(0,v.currentTime+m.v));
  else if(m.c==='to')v.currentTime=Math.min(end,Math.max(0,m.v));
  else if(m.c==='rate')v.playbackRate=Math.min(3,Math.max(.25,m.v));
  else if(m.c==='enter')enter(v);
  else if(m.c==='cc'){var s=subs(v);if(s.yt){if((m.v>=0)!==(s.i>=0))s.yt.click()}
    else s.t.forEach(function(t,k){t.mode=k===m.v?'showing':'disabled'})}
  setTimeout(send,60)}

// ---- Chặn cửa sổ quảng cáo ----
function other(u){return /^https?:$/.test(u.protocol)&&site(u.hostname)!==site(location.hostname)}
function stub(){var n=function(){};return {closed:false,close:function(){this.closed=true},focus:n,blur:n,postMessage:n,moveTo:n,
  resizeTo:n,opener:null,location:{href:'',assign:n,replace:n},document:{write:n,writeln:n,open:n,close:n,body:null}}}
function parse(u){try{return new URL(u,document.baseURI)}catch(e){return null}}
var open=window.open;
window.open=function(u){if(!cfg.block)return open.apply(window,arguments);
  var x=u?parse(u):null;
  if(x&&(LOGIN.test(x.hostname)||(window===window.top&&!other(x))))return open.apply(window,arguments);
  post({t:'blocked',url:x?x.href.slice(0,1500):''});return stub()};
var click=HTMLElement.prototype.click;
HTMLElement.prototype.click=function(){if(cfg.block&&this instanceof HTMLAnchorElement&&this.href&&!this.hasAttribute('download')){
  var x=parse(this.href);if(x&&other(x)&&!LOGIN.test(x.hostname)){post({t:'blocked',url:x.href.slice(0,1500)});return}}
  return click.apply(this,arguments)};
window.addEventListener('click',function(e){look();if(!cfg.block)return;
  var a=e.composedPath().filter(function(n){return n instanceof HTMLAnchorElement&&n.href})[0];if(!a)return;
  var x=parse(a.href);if(!x||!other(x)||LOGIN.test(x.hostname))return;
  var r=a.getBoundingClientRect(),bad=!e.isTrusted||r.width*r.height>innerWidth*innerHeight*.35||
    +getComputedStyle(a).opacity<.1||!(a.innerText.trim()||a.querySelector('img,svg,picture'));
  if(bad){e.preventDefault();e.stopImmediatePropagation();post({t:'blocked',url:x.href.slice(0,1500)})}
  else post({t:'link',url:x.href.slice(0,1500)})},true);

// Trang có trình phát: app chặn thêm việc tự nhảy sang trang lạ.
// Mức mạnh: giấu ô quảng cáo theo tên thường gặp, chừa khung có trình phát.
var sheet=null;
function hide(){if(!document.adoptedStyleSheets)return;var on=cfg.block>2;if(on===!!sheet)return;
  if(!on){document.adoptedStyleSheets=[].slice.call(document.adoptedStyleSheets).filter(function(s){return s!==sheet});sheet=null;return}
  sheet=new CSSStyleSheet();sheet.replaceSync(':is(ins.adsbygoogle,[id^="google_ads_"],[id^="div-gpt-ad"],[class~="ads"],[class~="ad-banner"],'+
    '[class*="banner-ads"],[class*="ads-banner"],[id*="banner-ads"],[class*="popup-ads"],[class*="float-ads"],[class*="catfish"],[id*="catfish"],'+
    '[class*="quangcao"],[id*="quangcao"],[class*="quang-cao"],[id*="quang-cao"],.ytp-ad-overlay-container)'+
    ':not(html,body,:has(video,iframe[allowfullscreen],iframe[allow*="fullscreen"])){display:none!important}');
  document.adoptedStyleSheets=[].concat([].slice.call(document.adoptedStyleSheets),[sheet])}

var told=false;
function look(){if(told||!document.documentElement)return;
  var l=document.querySelectorAll('video,iframe[allowfullscreen],iframe[allow*="fullscreen"]');
  for(var i=0;i<l.length;i++){if(l[i].getBoundingClientRect().width>=300){told=true;post({t:'player'});return}}}
setInterval(function(){look();if(theater&&!theater.box.isConnected)restore();
  if(had){var v=pick();if(!v)send()}},2000);
document.addEventListener('DOMContentLoaded',look);
window.addEventListener('pagehide',function(){if(had){had=false;post({t:'none'})}});
post({t:'hello'});
})()''';
