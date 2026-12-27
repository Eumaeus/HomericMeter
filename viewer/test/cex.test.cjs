const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const C = require('../cex.js');

const root = path.resolve(__dirname, '../..');
function read(p) {
  return C.parseCEX(fs.readFileSync(path.join(root, p), 'utf8'), p);
}
function list(dir, filter = () => true) {
  return fs.readdirSync(path.join(root, dir), { withFileTypes: true }).flatMap(e => {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) return list(p, filter);
    return e.name.endsWith('.cex') && filter(p) ? [p] : [];
  }).sort();
}
const iliad = 'urn:cts:greekLit:tlg0012.tlg001.allen:';

test('reads all pilot analyses and their word-to-syllable links', () => {
  const corpus = C.buildCorpus(list('data/pilot').map(read));
  assert.equal(corpus.works.size, 5);
  assert.equal(corpus.lines.size, 127);
  assert.equal(corpus.candidates.size, 171);
  assert.deepEqual(corpus.warnings, []);

  const first = corpus.lines.get(iliad + '1.1');
  const c = C.defaultCandidate(first);
  assert.equal(first.text, 'μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος');
  assert.equal(first.candidates.length, 2);
  assert.equal(c.id, 'a1');
  const shared = c.syllables.find(s => s.text === 'να');
  assert.deepEqual(Array.from(c.reverse.get(shared.urn)), [
    'urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1',
    'urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token2'
  ]);
  assert.equal(c.boundaries.filter(b => b.rank === 'primary').length, 1);
  assert.equal(corpus.lines.get(iliad + '1.3').decision.status, 'tied');
  assert.equal(corpus.lines.get(iliad + '1.113').info.status, 'unscanned');
  assert(corpus.lines.has('urn:cts:greekLit:tlg0013.tlg002.fucex:137a'));
});

test('combines the complete source and token corpora', () => {
  const files = list('Texts').reverse().map(read);
  const corpus = C.buildCorpus(files);
  assert.equal(corpus.lines.size, 29166);
  let tokens = 0;
  for (const l of corpus.lines.values()) tokens += l.tokens.length;
  assert.equal(tokens, 240681);

  const merged = C.buildCorpus([read('data/pilot/tlg0012_tlg001_allen/analysis.cex'), ...files]);
  const w = merged.works.get('urn:cts:greekLit:tlg0012.tlg001.allen');
  assert.equal(w.lines.length, 15682);
  assert.equal(w.lines[100].ref, '1.101');
  assert.equal(w.lines[0].candidates.length, 2);
  assert.equal(w.lines[100].candidates.length, 0);
});

test('standalone indexes work in either loading order', () => {
  const analysis = read('test/fixtures/iliad-1.1/analysis.cex');
  analysis.relations = [];
  analysis.collections.delete('alignments');
  const index = read('test/fixtures/iliad-1.1/token_syllable.cex');
  for (const files of [[index, analysis], [analysis, index]]) {
    const c = C.defaultCandidate(C.buildCorpus(files).lines.get(iliad + '1.1'));
    assert.equal(c.links.size, 5);
  }
});

test('a later analysis replaces overlapping candidates', () => {
  const a = read('test/fixtures/iliad-1.1/analysis.cex');
  const b = read('test/fixtures/iliad-1.1/analysis.cex');
  const removed = b.collections.get('candidates')[1].candidate;
  b.collections.set('candidates', b.collections.get('candidates').slice(0, 1));
  b.passages = b.passages.filter(([u]) => C.locate(u).candidate !== removed);
  for (const name of ['alignments', 'boundaries', 'phenomena', 'syllables']) {
    b.collections.set(name, (b.collections.get(name) || []).filter(r => {
      const u = r.candidate || r.syllable;
      return C.locate(u).candidate !== removed;
    }));
  }
  const corpus = C.buildCorpus([a, b]);
  assert.equal(corpus.lines.get(iliad + '1.1').candidates.length, 1);
  assert.equal(corpus.warnings.length, 1);
});

test('preserves text and rejects malformed input', () => {
  const f = C.parseCEX('\ufeff#!cexversion\r\n3.0\r\n#!ctsdata\r\n' + iliad + '1.1#  μῆνιν  \r\n');
  assert.equal(f.passages[0][1], '  μῆνιν  ');
  assert.throws(() => C.parseCEX('not a CEX file', 'bad.cex'), /bad.cex/);
  assert.throws(() => C.parseCEX('#!cexversion\n2.0\n'), /unsupported CEX version/);
  assert.throws(() => C.parseCEX('#!ctsdata\ninvalid\n'), /delimiter/);
});

test('bundled viewer data matches the committed pilot files', () => {
  const script = fs.readFileSync(path.join(root, 'viewer/pilot-data.js'), 'utf8');
  const encoded = JSON.parse(script.match(/window\.HOMERIC_PILOT = (.*);/)[1]);
  const bundled = JSON.parse(zlib.gunzipSync(Buffer.from(encoded, 'base64')).toString('utf8'));
  const expected = list('data/pilot', p => p.endsWith('/analysis.cex'));
  assert.equal(bundled.length, expected.length);
  bundled.forEach((f, i) => {
    assert.equal(f.content, fs.readFileSync(path.join(root, expected[i]), 'utf8'));
  });
});

test('reads separate CTS blocks and multiple CITE Relations blocks', () => {
  const content = fs.readFileSync(path.join(root, 'test/fixtures/iliad-1.1/analysis.cex'), 'utf8');
  const f = C.parseCEX(content);
  assert.equal(content.split('\n').filter(l => l === '#!ctsdata').length, 7);
  assert.deepEqual(f.warnings, []);
  assert.equal(f.collections.get('metricalRelations').length, 7);

  const relation = 'urn:cite2:homericmeter:metricalRelations.v1:annotates';
  const extra = [
    'urn:cite2:homericmeter:phenomena.v1:p1',
    relation,
    'urn:cite2:hmt:vaimg.v1:VA012RN_0013@0.0611,0.2252,0.4675,0.0901'
  ];
  const multiple = C.parseCEX(content + '\n#!citerelations\n' + extra.join('#') + '\n');
  assert.deepEqual(multiple.citeRelations.at(-1), extra);
  assert.equal(multiple.citeRelations.length, f.citeRelations.length + 1);

  // The viewer must use the new relations even when alignment records are absent.
  f.collections.delete('alignments');
  const c = C.defaultCandidate(C.buildCorpus([f]).lines.get(iliad + '1.1'));
  assert.equal(c.links.size, 5);
  assert.equal(c.feet.size, c.syllables.length);
  assert.equal(c.quantities.size, c.syllables.length);

  const legacy = C.parseCEX(content.replace('\n#!citerelations\n', '\n#!relations\n')
    .replaceAll('metricalRelations', 'relationTypes'));
  assert.deepEqual(legacy.relations, f.relations);
  assert.deepEqual(legacy.warnings, []);
});

test('rejects malformed CITE Relations', () => {
  const a = iliad + '1.1';
  const r = 'urn:cite2:homericmeter:metricalRelations.v1:analysisOf';
  for (const row of [`${a}#${r}`, `${a}#${r}#${a}#extra`, `invalid#${r}#${a}`,
                     `${a}#${a}#${a}`, `${a}#urn:cite2:homericmeter:metricalRelations.v1:#${a}`,
                     `${a}#${r}#`]) {
    assert.throws(() => C.parseCEX('#!citerelations\n' + row + '\n', 'bad.cex'), /bad\.cex, line 2/);
  }
});
