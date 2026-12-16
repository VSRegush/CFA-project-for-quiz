// Extracts questions from the Kaplan quiz-print PDFs.
//
// Run with macOS's built-in JavaScript for Automation (no extra installs):
//   osascript -l JavaScript Tools/extract_pdfs.js <output-folder> file1.pdf file2.pdf ...
//
// For every page it:
//   1. reads each text line together with its position on the page (PDFKit);
//   2. renders the page and scans the column where Kaplan draws the green
//      check-mark / red cross icons next to the answers;
//   3. tags every text line that sits next to an icon, so the Python parser
//      knows which lines form answer A, B, C and which one is correct.
//
// Output lines look like:   §17|OK§ B) owners but not lenders.
ObjC.import('PDFKit');
ObjC.import('AppKit');

function pageLines(pg) {
  var len = pg.numberOfCharacters;
  var sel = pg.selectionForRange($.NSMakeRange(0, len));
  if (sel.isNil()) return [];
  var raw = sel.selectionsByLine;
  var H = pg.boundsForBox(0).size.height;
  var items = [];
  for (var i = 0; i < raw.count; i++) {
    var l = raw.objectAtIndex(i);
    var s = l.string;
    if (s.isNil()) continue;
    s = s.js.replace(/[\r\n]+/g, ' ').trim();
    if (!s) continue;
    var r = l.boundsForPage(pg);
    items.push({ s: s, y: H - (r.origin.y + r.size.height / 2), x: r.origin.x, x2: r.origin.x + r.size.width });
  }
  // Keep the PDF reading order, but merge consecutive pieces that sit on the
  // same visual line (e.g. "Question #1 of 77" + "Question ID", superscripts).
  var lines = [];
  items.forEach(function (it) {
    var last = lines[lines.length - 1];
    if (last && Math.abs(last.y - it.y) < 5 && it.x >= last.x2 - 1) {
      last.s += (Math.abs(last.y - it.y) < 2.5 ? ' ' : (it.y < last.y ? '^' : '')) + it.s; last.x2 = it.x2;
    } else lines.push({ s: it.s, y: it.y, x: it.x, x2: it.x2 });
  });
  return lines;
}

function pageIcons(pg) {
  var b = pg.boundsForBox(0);
  var W = b.size.width, H = b.size.height;
  var img = pg.thumbnailOfSizeForBox($.NSMakeSize(W * 2, H * 2), 0);
  var rep = $.NSBitmapImageRep.imageRepWithData(img.TIFFRepresentation);
  var PW = rep.pixelsWide, PH = rep.pixelsHigh;
  var XC = Math.round(PW * 1022 / 1200);
  var XS = [XC - 9, XC - 5, XC, XC + 5, XC + 9];
  var icons = [], cur = null;
  for (var y = 0; y < PH; y += 2) {
    var col = null;
    for (var q = 0; q < XS.length && !col; q++) {
      var c = rep.colorAtXY(XS[q], y);
      if (c.isNil()) continue;
      var R = c.redComponent * 255, G = c.greenComponent * 255, B = c.blueComponent * 255;
      if (G > 120 && G - R > 40 && B < 120) col = 'OK';
      else if (R > 150 && R - G > 80 && R - B > 50) col = 'X';
    }
    if (col) {
      if (cur && cur.col == col && y - cur.end <= 8) cur.end = y;
      else { cur = { col: col, start: y, end: y }; icons.push(cur); }
    }
  }
  var sy = PH / H;
  return icons
    .filter(function (o) { return o.end - o.start >= 10; })
    .map(function (o) { return { col: o.col, y: (o.start + o.end) / 2 / sy }; });
}

function run(argv) {
  var out = argv[0], log = [], iconId = 0;
  for (var k = 1; k < argv.length; k++) {
    var p = argv[k];
    var doc = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(p));
    var n = doc.pageCount, s = '', nIcons = 0, nOK = 0;
    for (var i = 0; i < n; i++) {
      var pg = doc.pageAtIndex(i);
      var lines = pageLines(pg);
      var icons = pageIcons(pg);
      icons.forEach(function (ic) { ic.id = iconId++; nIcons++; if (ic.col == 'OK') nOK++; });
      s += '\n=====PAGE ' + (i + 1) + '=====\n';
      // attach answer lines to the nearest icon
      lines.forEach(function (ln) {
        var best = null, bd = 1e9;
        icons.forEach(function (ic) { var d = Math.abs(ic.y - ln.y); if (d < bd) { bd = d; best = ic; } });
        if (best && bd < 13 && ln.x > 70 && ln.x < 300) ln.icon = best;
      });
      var emitted = {};
      lines.forEach(function (ln) {
        if (!ln.icon) { s += ln.s + '\n'; return; }
        if (emitted[ln.icon.id]) return;
        emitted[ln.icon.id] = true;
        // emit the whole answer, top-to-bottom, the first time we meet it
        lines.filter(function (o) { return o.icon === ln.icon; })
          .sort(function (a, b) { return a.y - b.y; })
          .forEach(function (o) { s += '§' + o.icon.id + '|' + o.icon.col + '§ ' + o.s + '\n'; });
      });
    }
    var name = p.split('/').pop().replace(/(\.pdf)+$/i, '');
    $(s).writeToFileAtomicallyEncodingError(out + '/' + name + '.txt', true, $.NSUTF8StringEncoding, null);
    log.push(name + ': pages=' + n + ' icons=' + nIcons + ' correct=' + nOK);
  }
  return log.join('\n');
}
