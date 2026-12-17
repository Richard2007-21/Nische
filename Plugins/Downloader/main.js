// Downloader für die Ablage: Links (oder Text mit Links) auf die Aktion ziehen. Lädt mit yt-dlp von YouTube,
// Instagram, TikTok, Vimeo, X und über tausend weiteren Seiten; was yt-dlp nicht kennt, lädt curl als Datei.
// Spotify und Apple Music: Titel und Künstler lesen und denselben Song von YouTube Music laden.

var DE = nische.language !== "en";
function t(de, en) { return DE ? de : en; }

nische.onDrop = async function (items) {
  var links = [];
  items.forEach(function (i) {
    if (i.type === "link") links.push(i.url);
    else if (i.type === "text") {
      var m = i.text.match(/https?:\/\/[^\s<>"']+/g);
      if (m) links = links.concat(m);
    }
  });
  links = links.filter(function (l, k) { return links.indexOf(l) === k; });
  if (!links.length) { nische.notify(t("Kein Link zum Laden", "No link to download")); return; }

  var geladen = [], fehler = null;
  for (var k = 0; k < links.length; k++) {
    var vor = links.length > 1 ? (k + 1) + "/" + links.length + " · " : "";
    try {
      var datei = await laden(links[k], vor);
      if (datei) geladen.push(datei);
    } catch (e) {
      fehler = String((e && e.message) || e);
      nische.log("Fehler bei " + links[k] + ": " + fehler);
    }
  }
  if (!geladen.length) throw new Error(fehler || t("Download fehlgeschlagen", "Download failed"));
  // Keine Meldung mit dem Titel (zu lang): Fertig zeigt der Ring, er wird weiß mit Haken (Richard 17.12.2026)
};

/// Ein Link: Musikdienst → Suche auf YouTube Music, sonst yt-dlp, sonst curl
async function laden(url, vor) {
  var s = nische.settings;
  var ziel = s.ziel === "ablage" ? nische.tempDir : nische.downloadsDir;
  var ton = s.nurTon === true;
  var quelle = url;
  var host = (url.match(/^https?:\/\/([^\/?#]+)/i) || [])[1] || "";
  host = host.toLowerCase().replace(/^www\./, "");

  if (s.musik !== false && /(^|\.)(open\.spotify\.com|play\.spotify\.com|spotify\.link|spoti\.fi|music\.apple\.com|itunes\.apple\.com)$/.test(host)) {
    nische.progress(-1, vor + t("Sucht Song …", "Finding song …"));
    var song = await songSuchen(url);
    if (!song) throw new Error(t("Song nicht erkannt", "Song not recognized"));
    quelle = "ytsearch1:" + song + " audio";
    ton = true;
  }

  // Link auf eine einfache Datei (PDF, ZIP, Bild …): gleich als Datei laden, nicht als „Video“
  var endung = (url.split(/[?#]/)[0].match(/\.([a-z0-9]{2,5})$/i) || [])[1];
  if (!ton && quelle === url && endung && DATEIEN.indexOf(endung.toLowerCase()) >= 0) {
    var d0 = await dateiLaden(url, ziel, vor);
    if (d0) return fertig(d0, ziel);
    throw new Error(t("Datei ließ sich nicht laden", "Could not download the file"));
  }

  nische.progress(-1, vor + t("Startet …", "Starting …"));
  var args = ["--newline", "--progress", "--no-simulate", "--no-mtime", "--no-playlist", "--no-colors",
              // Halbe Teile im eigenen Ordner: Wird abgebrochen, bleibt in Downloads nichts liegen
              "-P", ziel, "-P", "temp:" + nische.tempDir + "/teile", "-o", "%(title).120B.%(ext)s",
              "--progress-template", "download:NISCHE|%(progress._percent_str)s",
              "--print", "after_move:DATEI|%(filepath)s"];
  if (ton) {
    args.push("-f", "ba[ext=m4a]/ba/b", "-x", "--audio-format", "m4a", "--embed-thumbnail", "--embed-metadata");
  } else {
    var res = s.qualitaet && s.qualitaet !== "best" ? "res:" + s.qualitaet : "res";
    if (s.quicktime !== false) {
      args.push("-f", "bv*+ba/b", "-S", "vcodec:h264," + res + ",acodec:m4a", "--merge-output-format", "mp4");
    } else {
      args.push("-f", "bv*+ba/b", "-S", res);
    }
  }
  var ck = await cookieArgs(), cookieKaputt = ck.kaputt;
  var r = await ytLauf(ck.args.concat(args, [quelle]), vor);
  // Anmeldung nicht lesbar (Browser fehlt, Schlüsselbund abgelehnt …): ohne sie weiter versuchen
  if (!r.datei && ck.args.length && COOKIEFEHLER.test(r.fehler || "")) {
    cookieKaputt = r.fehler;
    nische.log("Cookies nicht lesbar: " + r.fehler);
    if (String(nische.settings.cookies || "off") !== "file") browserKaputt = String(nische.settings.cookies);
    ck.args = [];
    r = await ytLauf(args.concat([quelle]), vor);
  }
  // YouTube hält yt-dlp manchmal für einen Bot („Sign in to confirm you're not a bot“). Dann klappt es
  // meist noch über andere YouTube-Zugänge (eingebetteter Player, Handy-Seite, VR-App).
  var youtube = /(^|\.)(youtube\.com|youtu\.be|youtube-nocookie\.com)$/.test(host) || quelle.indexOf("ytsearch") === 0;
  if (!r.datei && youtube && BOT.test(r.fehler || "")) {
    nische.log("YouTube blockt, neuer Versuch über andere Zugänge");
    nische.progress(-1, vor + t("Neuer Versuch …", "Retrying …"));
    var r2 = await ytLauf(ck.args.concat(args, ["--extractor-args", "youtube:player_client=web_embedded,mweb,android_vr,tv", quelle]), vor);
    if (r2.datei || !BOT.test(r2.fehler || "")) r = r2;
  }
  var datei = r.datei, letzterFehler = r.fehler;

  if (r.code === 0 && datei) return fertig(datei, ziel);

  // Seite, die yt-dlp nicht kennt: als einfache Datei laden (PDF, ZIP, Bild …)
  if (!ton && quelle === url && (!letzterFehler || /Unsupported URL|no video|No media found/i.test(letzterFehler))) {
    var direkt = await dateiLaden(url, ziel, vor);
    if (direkt) return fertig(direkt, ziel);
  }
  if (cookieKaputt) {
    throw new Error(s.cookies === "file"
      ? t("cookies.txt nicht gefunden: Pfad in den Einstellungen prüfen", "cookies.txt not found: check the path in the settings")
      : t("Anmeldung aus dem Browser nicht lesbar: dort „Datei cookies.txt“ wählen", "Can't read the browser sign-in: choose “cookies.txt file” there"));
  }
  if (BOT.test(letzterFehler || "")) {
    throw new Error(s.cookies && s.cookies !== "off"
      ? t("YouTube blockt: Anmeldung abgelaufen, cookies.txt neu exportieren", "YouTube is blocking: sign-in expired, export cookies.txt again")
      : t("YouTube blockt: bei „Anmeldung aus dem Browser“ „Datei cookies.txt“ wählen", "YouTube is blocking: choose “cookies.txt file” under “Sign in from browser”"));
  }
  throw new Error(kurz(letzterFehler) || t("Download fehlgeschlagen", "Download failed"));
}

/// Meldung von YouTube, wenn es yt-dlp für einen Bot hält oder eine Anmeldung will
var BOT = /Sign in|login required|confirm you.re not a bot|cookies/i;
/// yt-dlp kann die Anmeldung aus dem Browser nicht lesen (vor BOT prüfen, das passt auch auf „cookies“)
var COOKIEFEHLER = /cookies database|binarycookies|keyring|could not .*cookie|failed to .*cookie|unable to .*cookie|Operation not permitted/i;

/// Anmeldung für yt-dlp aus „Anmeldung aus dem Browser“. Eine cookies.txt wird erst in den eigenen Ordner
/// kopiert, weil yt-dlp die Datei am Ende neu schreibt; das Original bleibt so, wie es ist.
/// Browser, dessen Anmeldung schon einmal nicht lesbar war (z. B. nicht installiert): nicht bei jedem Download erneut
/// versuchen. Vorher lief so jeder Download zweimal an (Fehleranalyse 17.12.2026: Chrome gewählt, aber nicht da).
var browserKaputt = null;

async function cookieArgs() {
  var wahl = String(nische.settings.cookies || "off");
  if (wahl === "off") return { args: [] };
  if (wahl === browserKaputt) return { args: [], kaputt: wahl };
  if (wahl !== "file") return { args: ["--cookies-from-browser", wahl] };
  var pfad = String(nische.settings.cookiesFile || "").trim().replace(/^["']|["']$/g, "");
  if (!pfad) pfad = nische.downloadsDir + "/www.youtube.com_cookies.txt";
  if (pfad.charAt(0) === "~") pfad = nische.homeDir + pfad.slice(1);
  var kopie = nische.tempDir + "/cookies.txt";
  var c = await nische.run("cp", ["-f", pfad, kopie], { timeout: 20 });
  if (c.code !== 0) { nische.log("cookies.txt fehlt: " + pfad); return { args: [], kaputt: pfad }; }
  return { args: ["--cookies", kopie] };
}

/// Ein Lauf von yt-dlp: Code, fertige Datei und letzte Fehlermeldung
async function ytLauf(args, vor) {
  var datei = null, letzterFehler = null;
  var r = await nische.run("yt-dlp", args, {
    timeout: 3 * 3600,
    onOutput: function (z) {
      var m = /^NISCHE\|\s*([\d.]+)%/.exec(z);
      if (m) {
        var p = Math.min(1, parseFloat(m[1]) / 100);
        nische.progress(p, vor + Math.round(p * 100) + " %");
        return;
      }
      var d = /^DATEI\|(.+)$/.exec(z);
      if (d) { datei = d[1]; return; }
      var schon = /^\[download\] (.+) has already been downloaded/.exec(z);
      if (schon) { datei = schon[1]; return; }
      if (/^\[(Merger|ExtractAudio|VideoConvertor|FixupM3u8|EmbedThumbnail|Metadata)\]/.test(z)) {
        nische.progress(-1, vor + t("Fertig machen …", "Finishing …"));
      }
      var e = /^ERROR: (.*)$/.exec(z);
      if (e) letzterFehler = e[1];
    }
  });
  return { code: r.code, datei: r.code === 0 ? datei : null, fehler: letzterFehler };
}

function fertig(datei, ziel) {
  if (nische.settings.inAblage !== false || nische.settings.ziel === "ablage") nische.shelf.add(datei);
  return datei;
}

/// Endungen, die als einfache Datei geladen werden
var DATEIEN = ["pdf", "zip", "dmg", "pkg", "rar", "7z", "gz", "tar", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages",
               "numbers", "key", "txt", "csv", "json", "xml", "rtf", "epub", "png", "jpg", "jpeg", "gif", "webp", "heic",
               "svg", "tif", "tiff", "ico", "icns", "ttf", "otf", "woff2", "iso", "exe", "apk", "ipa", "swift", "py", "js"];

/// Fehler von yt-dlp verständlich und kurz
function kurz(f) {
  if (!f) return null;
  var regeln = [
    [/Unable to download webpage|Failed to resolve|Name or service not known|nodename nor servname|timed out/i, t("Seite nicht erreichbar", "Page not reachable")],
    [/Unsupported URL/i, t("Diese Seite wird nicht unterstützt", "This site isn't supported")],
    [/HTTP Error 404|not found/i, t("Nicht gefunden (404)", "Not found (404)")],
    [/HTTP Error 403|Forbidden/i, t("Zugriff verweigert (403)", "Access denied (403)")],
    [BOT, t("Anmeldung nötig: bei „Anmeldung aus dem Browser“ „Datei cookies.txt“ wählen", "Sign-in needed: choose “cookies.txt file” under “Sign in from browser”")],
    [/Private video|private/i, t("Privates Video", "Private video")],
    [/Video unavailable|not available/i, t("Nicht verfügbar", "Not available")],
    [/live event|is live/i, t("Live-Videos gehen nicht", "Live videos aren't supported")]
  ];
  for (var i = 0; i < regeln.length; i++) if (regeln[i][0].test(f)) return regeln[i][1];
  return f.replace(/^\[[^\]]+\]\s*[^:]*:\s*/, "").slice(0, 70);
}

/// Einfache Datei mit curl: Name vom Server oder aus der Adresse, nichts wird überschrieben
async function dateiLaden(url, ziel, vor) {
  nische.progress(-1, vor + t("Lädt Datei …", "Downloading file …"));
  var datei = null;
  var r = await nische.run("curl", ["-L", "--fail", "--progress-bar", "--output-dir", ziel, "-O", "-J", "--no-clobber",
                                    "-w", "DATEI|%{filename_effective}\n", url], {
    timeout: 3 * 3600,
    onOutput: function (z) {
      var m = /([\d.]+)%\s*$/.exec(z);
      if (m) { var p = parseFloat(m[1]) / 100; nische.progress(p, vor + Math.round(p * 100) + " %"); return; }
      var d = /^DATEI\|(.+)$/.exec(z);
      if (d && d[1]) datei = d[1].charAt(0) === "/" ? d[1] : ziel + "/" + d[1];
    }
  });
  return r.code === 0 ? datei : null;
}

/// Titel und Künstler: Apple Music über die iTunes-Abfrage (Kennung des Songs im Link), Spotify aus den
/// Vorschau-Angaben der Seite (die gibt es nur ohne Browser-Kennung)
async function songSuchen(url) {
  var id = (/[?&]i=(\d+)/.exec(url) || /\/song\/[^\/]+\/(\d+)/.exec(url) || [])[1];
  if (/(music|itunes)\.apple\.com/.test(url) && id) {
    var land = (/(?:music|itunes)\.apple\.com\/([a-z]{2})\//.exec(url) || [])[1] || "us";
    var l = await nische.fetch("https://itunes.apple.com/lookup?id=" + id + "&country=" + land);
    try {
      var r0 = JSON.parse(l.text).results[0];
      if (r0 && r0.trackName) return r0.trackName + " " + r0.artistName;
    } catch (e) {}
  }
  var r = await nische.fetch(url);
  if (r.status !== 200) return null;
  function meta(p) {
    var m = new RegExp('<meta[^>]+(?:property|name)="' + p + '"[^>]+content="([^"]*)"', "i").exec(r.text)
         || new RegExp('<meta[^>]+content="([^"]*)"[^>]+(?:property|name)="' + p + '"', "i").exec(r.text);
    return m ? entity(m[1]) : "";
  }
  var titel = meta("og:title"), text = meta("og:description");
  if (!titel) return null;
  var kuenstler = meta("music:musician_description");
  if (/spotify/.test(r.url || url)) {
    // „Künstler · Album · Song · 1987“
    if (!kuenstler) kuenstler = text.split(" · ")[0] || "";
  } else {
    // „„Song“ von Künstler bei Apple Music“ / „“Song” by Artist on Apple Music“
    var a = /^(.*?) (?:von|by) (.*?) (?:bei|on) Apple Music/i.exec(titel);
    if (a) { titel = a[1]; kuenstler = kuenstler || a[2]; }
    titel = titel.replace(/ (?:bei|on) Apple Music$/i, "").replace(/^[„“"”]+|[„“"”]+$/g, "");
  }
  return (titel + " " + kuenstler).trim();
}

function entity(s) {
  return s.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;|&#x27;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">");
}
