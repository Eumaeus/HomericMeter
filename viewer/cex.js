/* Linear-time reader for HomericMeter CEX files. Classic script: works from file://. */
(function (root) {
  'use strict';

  const LAYERS = new Set(['tok', 'syll', 'quant', 'feet', 'half', 'meter']);
  const INDEXES = {
    token_syllable: 'contributesTo',
    syllable_foot: 'inFoot',
    token_nucleus: 'hasNucleusIn',
    syllable_quantity: 'hasQuantity'
  };
  const LINK_TYPES = new Set(['contributesTo', 'hasNucleusIn', 'inFoot', 'hasQuantity', 'analysisOf']);

  function splitCTS(u) {
    if (typeof u !== 'string' || !u.startsWith('urn:cts:')) return null;
    const a = u.indexOf(':', 8);
    if (a < 0) return null;
    const b = u.indexOf(':', a + 1);
    if (b < 0) return null;
    return { base: u.slice(0, b), ref: u.slice(b + 1) };
  }

  function classifyBase(base) {
    const dot = base.lastIndexOf('.');
    const layer = base.slice(dot + 1);
    if (LAYERS.has(layer)) return { work: base.slice(0, dot), layer };
    return { work: base, layer: 'source' };
  }

  // Resolve any CTS passage to its source line and, where applicable, its candidate.
  const baseCache = new Map();
  function locate(u) {
    const p = splitCTS(u);
    if (!p || !p.ref) return null;
    let c = baseCache.get(p.base);
    if (!c) {
      c = classifyBase(p.base);
      if (baseCache.size > 1000) baseCache.clear();
      baseCache.set(p.base, c);
    }
    let ref = p.ref;
    let m;
    if (c.layer === 'tok') {
      m = /^(.*)\.token(\d+)$/.exec(ref);
      if (!m) return null;
      return { work: c.work, layer: c.layer, ref: m[1], line: c.work + ':' + m[1], number: Number(m[2]) };
    }
    if (c.layer !== 'source') {
      if (c.layer === 'meter') m = /^(.*)\.(a\d+)$/.exec(ref);
      else if (c.layer === 'half') m = /^(.*)\.(a\d+)\.half(\d+)$/.exec(ref);
      else if (c.layer === 'feet') m = /^(.*)\.(a\d+)\.foot(\d+)$/.exec(ref);
      else m = /^(.*)\.(a\d+)\.foot(\d+)(?:\.syl(\d+))?$/.exec(ref);
      if (!m) return null;
      return {
        work: c.work, layer: c.layer, ref: m[1], line: c.work + ':' + m[1],
        candidate: c.work + '.meter:' + m[1] + '.' + m[2],
        analysis: m[2], foot: Number(m[3] || 0), position: Number(m[4] || 0)
      };
    }
    return { work: c.work, layer: 'source', ref, line: u };
  }

  function add(map, key, value) {
    let list = map.get(key);
    if (!list) { list = []; map.set(key, list); }
    list.push(value);
  }

  function parseCEX(content, name = 'CEX') {
    if (content.charCodeAt(0) === 0xfeff) content = content.slice(1);
    const file = {
      name, catalogs: [], licenses: [], passages: [], collections: new Map(),
      relations: [], citeRelations: [], warnings: [], analysisLines: new Set()
    };
    const rows = content.split('\n');
    let block = null;
    let header = null;
    let useful = 0;
    const unknown = new Set();
    const seen = new Set();

    for (let i = 0; i < rows.length; i++) {
      let row = rows[i];
      if (row.endsWith('\r')) row = row.slice(0, -1);
      const trimmed = row.trim();
      if (trimmed.startsWith('#!')) {
        block = trimmed.slice(2);
        header = null;
        continue;
      }
      if (!trimmed || trimmed.startsWith('//')) continue;
      const fail = message => { throw new Error(`${name}, line ${i + 1}: ${message}`); };
      if (block === null) fail('content before the first CEX block.');

      if (block === 'cexversion') {
        if (trimmed !== '3.0') fail(`unsupported CEX version ${trimmed}.`);
      } else if (block === 'citelibrary') {
        const k = row.indexOf('#');
        if (k >= 0 && row.slice(0, k) === 'license' && row.slice(k + 1)) file.licenses.push(row.slice(k + 1));
      } else if (block === 'ctscatalog') {
        const fields = row.split('#');
        if (!header) {
          header = fields;
          if (!header.includes('urn')) fail('CTS catalog has no urn column.');
          continue;
        }
        if (fields.length !== header.length) fail('catalog row does not match its header.');
        const cat = Object.create(null);
        header.forEach((h, j) => { cat[h] = fields[j]; });
        const p = splitCTS(cat.urn);
        if (!p) fail('invalid catalog URN.');
        cat.base = p.base;
        file.catalogs.push(cat);
      } else if (block === 'ctsdata') {
        const k = row.indexOf('#');
        if (k < 0) fail('CTS record has no # delimiter.');
        const u = row.slice(0, k);
        const loc = locate(u);
        if (!loc) fail(`invalid or unsupported CTS passage ${u}.`);
        if (seen.has(u)) fail(`duplicate CTS passage ${u}.`);
        seen.add(u);
        file.passages.push([u, row.slice(k + 1)]);
        if (loc.candidate) file.analysisLines.add(loc.line);
        useful++;
      } else if (block === 'citedata') {
        const fields = row.split('#');
        if (!header) { header = fields; continue; }
        if (fields.length !== header.length) fail('annotation row does not match its header.');
        const record = Object.create(null);
        header.forEach((h, j) => { record[h] = fields[j]; });
        const m = /^urn:cite2:homericmeter:([^.]+)\.v1:/.exec(record.urn || '');
        if (!m) {
          unknown.add('citedata (other collections)');
          continue;
        }
        add(file.collections, m[1], record);
        if (m[1] === 'lines' && record.line) file.analysisLines.add(record.line);
        if (m[1] === 'candidates' && record.line) file.analysisLines.add(record.line);
        useful++;
      } else if (Object.prototype.hasOwnProperty.call(INDEXES, block)) {
        const fields = row.split('#');
        if (!header) { header = fields; continue; }
        if (fields.length !== 2) fail('index record must have two fields.');
        file.relations.push([fields[0], INDEXES[block], fields[1]]);
        useful++;
      } else if (block === 'citerelations') {
        const fields = row.split('#');
        if (fields.length !== 3) fail('relation record must have three fields.');
        const isCiteObject = u => {
          const m = /^urn:cite2:[^:\s]+:[^:.\s@,\-]+(?:\.[^:.\s@,\-]+)?:([^:\s@.,\-]+(?:-[^:\s@.,\-]+)?)(?:@([^@\s]+))?$/u.exec(u);
          return !!m && (m[2] === undefined || (!m[1].includes('-') && m[1] !== 'null'));
        };
        for (const u of [fields[0], fields[2]]) {
          if (!isCiteObject(u) && !/^urn:cts:[^:\s]+:[^:\s]+:\S*$/u.test(u)) {
            fail(`invalid relation endpoint ${u}.`);
          }
        }
        if (!isCiteObject(fields[1])) fail(`invalid relationship type ${fields[1]}.`);
        file.citeRelations.push([fields[0], fields[1], fields[2]]);
        const prefix = 'urn:cite2:homericmeter:metricalRelations.v1:';
        if (fields[1].startsWith(prefix)) {
          const type = fields[1].slice(prefix.length);
          if (LINK_TYPES.has(type)) file.relations.push([fields[0], type, fields[2]]);
        }
        useful++;
      } else if (block === 'relations') {
        // Previously generated pilot files used this header and collection.
        const fields = row.split('#');
        if (fields.length !== 3) fail('relation record must have three fields.');
        const type = fields[1].startsWith('urn:cite2:homericmeter:relationTypes.v1:')
          ? fields[1].slice(fields[1].lastIndexOf(':') + 1) : fields[1];
        file.citeRelations.push([fields[0], fields[1], fields[2]]);
        if (LINK_TYPES.has(type)) file.relations.push([fields[0], type, fields[2]]);
        useful++;
      } else if (block === 'citerelationset') {
        // The newer relation block uses a header row; accept named relation columns.
        const fields = row.split('#');
        if (!header) { header = fields.map(f => f.toLowerCase()); continue; }
        const si = header.findIndex(h => h === 'source' || h === 'subject');
        const ri = header.findIndex(h => h === 'relation' || h === 'type' || h === 'relationtype');
        const ti = header.findIndex(h => h === 'target' || h === 'object');
        if (si >= 0 && ri >= 0 && ti >= 0 && fields.length === header.length) {
          const type = fields[ri].startsWith('urn:cite2:') ? fields[ri].slice(fields[ri].lastIndexOf(':') + 1) : fields[ri];
          if (LINK_TYPES.has(type)) file.relations.push([fields[si], type, fields[ti]]);
          useful++;
        } else unknown.add(block);
      } else if (block === 'citecollections' || block === 'citeproperties') {
        // Annotation headers already name the fields.
      } else {
        unknown.add(block);
      }
    }
    if (!useful) throw new Error(`${name}: no readable HomericMeter text, tokens, analysis, or index data.`);
    for (const b of unknown) file.warnings.push(`${name}: ignored unsupported block #!${b}.`);
    return file;
  }

  function recordLine(collection, r) {
    switch (collection) {
      case 'lines':
      case 'candidates': return r.line;
      case 'tokens': return locate(r.token)?.line;
      case 'alignments':
      case 'boundaries':
      case 'phenomena': return locate(r.candidate)?.line;
      case 'syllables': return locate(r.syllable)?.line;
      case 'decisions':
      case 'diagnostics': return locate(r.target)?.line;
      default: return undefined;
    }
  }

  function classifyToken(text) {
    if (/[\u0370-\u03ff\u1f00-\u1fff]/u.test(text) && /\p{L}/u.test(text)) return 'word';
    if (/["“”\[\]…†‡]/u.test(text)) return 'editorial';
    return 'punctuation';
  }

  function buildCorpus(files) {
    const works = new Map();
    const lines = new Map();
    const candidates = new Map();
    const passages = new Map();
    const warnings = [];
    const owners = new Map();
    const pendingDiagnostics = [];
    let conflicts = 0;
    let replaced = 0;

    function work(id) {
      let w = works.get(id);
      if (!w) {
        w = { id, title: id.split(':').pop(), version: '', licenses: new Set(), lines: [], byRef: new Map(), sourceOrder: [], diagnostics: [] };
        works.set(id, w);
      }
      return w;
    }

    function line(u) {
      let l = lines.get(u);
      if (l) return l;
      const p = splitCTS(u);
      if (!p) return null;
      l = {
        urn: u, ref: p.ref, work: p.base, text: null, tokens: new Map(),
        candidates: [], info: null, decision: null, diagnostics: []
      };
      lines.set(u, l);
      work(p.base).lines.push(l);
      return l;
    }

    function candidate(u) {
      let c = candidates.get(u);
      if (c) return c;
      const loc = locate(u);
      if (!loc || !loc.candidate) return null;
      const l = line(loc.line);
      c = {
        urn: u, id: loc.analysis, info: null, syllables: new Map(),
        boundaries: [], phenomena: [], alignments: [], links: new Map(), reverse: new Map(),
        nuclei: new Map(), feet: new Map(), quantities: new Map(), halves: [],
        citeRelations: [], citeRelationKeys: new Set()
      };
      candidates.set(u, c);
      l.candidates.push(c);
      return c;
    }

    // Candidate identifiers belong to a release. A later analysis replaces the
    // earlier analysis of the same line instead of mixing the two releases.
    files.forEach((f, i) => {
      for (const l of f.analysisLines) {
        if (owners.has(l)) replaced++;
        owners.set(l, i);
      }
      for (const w of f.warnings) warnings.push(w);
    });
    if (replaced) warnings.push(`${replaced} overlapping line ${replaced === 1 ? 'analysis was' : 'analyses were'} replaced by a more recently loaded analysis file.`);

    function accepted(l, i) {
      return !l || !owners.has(l) || owners.get(l) === i;
    }

    files.forEach((f, i) => {
      const fileWorks = new Set();
      const sourceOrders = new Map();

      for (const cat of f.catalogs) {
        const c = classifyBase(cat.base);
        const w = work(c.work);
        if (cat.workTitle && (c.layer === 'source' || !w.hasCatalog)) {
          w.title = cat.workTitle;
          w.version = cat.versionLabel || '';
          w.hasCatalog = true;
        }
        fileWorks.add(c.work);
      }

      for (const [u, text] of f.passages) {
        const loc = locate(u);
        fileWorks.add(loc.work);
        if (loc.candidate && !accepted(loc.line, i)) continue;
        if (passages.has(u) && passages.get(u) !== text) conflicts++;
        passages.set(u, text);
        const l = line(loc.line);
        if (loc.layer === 'source') {
          l.text = text;
          add(sourceOrders, loc.work, u);
        } else if (loc.layer === 'tok') {
          l.tokens.set(u, { urn: u, text, number: loc.number, kind: classifyToken(text) });
        } else {
          const c = candidate(loc.candidate);
          if (loc.layer === 'syll' && loc.position) {
            c.syllables.set(u, { urn: u, text, foot: loc.foot, position: loc.position, info: null });
          }
        }
      }

      for (const [wid, order] of sourceOrders) {
        const w = work(wid);
        if (order.length >= w.sourceOrder.length) w.sourceOrder = order;
      }

      for (const [collection, records] of f.collections) {
        for (const r of records) {
          const lu = recordLine(collection, r);
          if (collection === 'runs' || collection === 'metricalRelations' || collection === 'relationTypes') continue;
          if (collection !== 'tokens' && collection !== 'diagnostics' && !accepted(lu, i)) continue;
          if (!lu) continue;
          const loc = locate(lu);
          if (!loc) continue;
          fileWorks.add(loc.work);

          if (collection === 'diagnostics') {
            pendingDiagnostics.push({ line: lu, work: loc.work, diagnostic: r });
            continue;
          }
          const l = line(lu);
          switch (collection) {
            case 'lines': l.info = r; break;
            case 'decisions': l.decision = r; break;
            case 'tokens': {
              const t = l.tokens.get(r.token);
              if (t) t.kind = r.kind;
              else {
                const tl = locate(r.token);
                l.tokens.set(r.token, { urn: r.token, text: r.label || '', number: tl?.number || 0, kind: r.kind });
              }
              break;
            }
            case 'candidates': {
              const c = candidate(r.candidate);
              if (c) c.info = r;
              break;
            }
            case 'syllables': {
              const sl = locate(r.syllable);
              const c = sl && candidate(sl.candidate);
              if (c) {
                if (!c.syllables.has(r.syllable)) c.syllables.set(r.syllable, { urn: r.syllable, text: r.label || '', foot: sl.foot, position: sl.position, info: null });
                c.syllables.get(r.syllable).info = r;
              }
              break;
            }
            case 'alignments':
            case 'boundaries':
            case 'phenomena': {
              const c = candidate(r.candidate);
              if (c) c[collection].push(r);
              break;
            }
          }
        }
      }
      for (const wid of fileWorks) for (const lic of f.licenses) work(wid).licenses.add(lic);
    });

    function link(c, token, syllable) {
      if (!c.links.has(token)) c.links.set(token, new Set());
      if (!c.reverse.has(syllable)) c.reverse.set(syllable, new Set());
      c.links.get(token).add(syllable);
      c.reverse.get(syllable).add(token);
    }

    // Standalone indexes supplement the main analysis. If an index refers to a
    // replaced analysis, ignore links whose syllables are absent.
    files.forEach((f, i) => {
      for (const [a, type, b] of f.relations) {
        if (type === 'contributesTo' || type === 'hasNucleusIn') {
          const loc = locate(b);
          if (!loc?.candidate) continue;
          if (f.analysisLines.size && !accepted(loc.line, i)) continue;
          const c = candidates.get(loc.candidate);
          if (!c || !c.syllables.has(b)) continue;
          if (type === 'contributesTo') link(c, a, b);
          else {
            if (!c.nuclei.has(a)) c.nuclei.set(a, new Set());
            c.nuclei.get(a).add(b);
          }
        } else if (type === 'inFoot' || type === 'hasQuantity') {
          const loc = locate(a);
          if (!loc?.candidate) continue;
          if (f.analysisLines.size && !accepted(loc.line, i)) continue;
          const c = candidates.get(loc.candidate);
          if (!c) continue;
          if (type === 'inFoot') c.feet.set(a, b);
          else c.quantities.set(a, b);
        }
      }
    });

    // Keep all typed relations for inspection, including annotation relations.
    const definitions = new Map();
    const annotations = new Map();
    for (const f of files) {
      for (const [collection, records] of f.collections) {
        for (const r of records) {
          if (collection === 'metricalRelations' || collection === 'relationTypes') definitions.set(r.urn, r);
          else if (r.urn) annotations.set(r.urn, r);
        }
      }
    }
    function relationCandidate(u) {
      const start = u.split('-')[0];
      const loc = locate(start);
      if (loc?.candidate) return candidates.get(loc.candidate);
      const annotation = annotations.get(u);
      const owner = annotation && locate(annotation.candidate);
      return owner?.candidate ? candidates.get(owner.candidate) : undefined;
    }
    function describe(u) {
      if (passages.has(u)) return passages.get(u);
      const annotation = annotations.get(u);
      if (annotation?.label) return annotation.label;
      const loc = locate(u);
      if (loc?.layer === 'syll' && loc.foot && !loc.position) return `Foot ${loc.foot}`;
      return u;
    }
    files.forEach((f, i) => {
      for (const [a, r, b] of f.citeRelations || []) {
        const c = relationCandidate(a) || relationCandidate(b);
        if (!c) continue;
        const loc = locate(c.urn);
        if (f.analysisLines.size && !accepted(loc.line, i)) continue;
        const key = JSON.stringify([a, r, b]);
        if (c.citeRelationKeys.has(key)) continue;
        c.citeRelationKeys.add(key);
        const definition = definitions.get(r);
        c.citeRelations.push({
          subject: a, relation: r, object: b,
          subjectLabel: describe(a), objectLabel: describe(b),
          label: definition?.label || r.slice(r.lastIndexOf(':') + 1),
          description: definition?.description || ''
        });
      }
    });

    for (const c of candidates.values()) {
      delete c.citeRelationKeys;
      // Alignments provide the same links if a partial export omits relations.
      if (!c.links.size) for (const a of c.alignments) link(c, a.token, a.syllable);
      c.syllables = Array.from(c.syllables.values()).sort((a, b) => a.foot - b.foot || a.position - b.position);
      for (const s of c.syllables) {
        const q = c.quantities.get(s.urn) || s.urn.replace(/\.syll:/, '.quant:');
        s.quantity = passages.get(q) || (s.info?.realized === 'long' ? '—' : s.info?.realized === 'short' ? '˘' : '?');
        const foot = c.feet.get(s.urn);
        if (foot) {
          const fl = locate(foot);
          if (fl?.foot) s.foot = fl.foot;
        }
      }
      c.syllables.sort((a, b) => a.foot - b.foot || a.position - b.position);
      const loc = locate(c.urn);
      c.meter = passages.get(c.urn) || '';
      for (let h = 1; h <= 2; h++) {
        const u = `${loc.work}.half:${loc.ref}.${loc.analysis}.half${h}`;
        if (passages.has(u)) c.halves.push({ urn: u, text: passages.get(u) });
      }
    }

    const diagnosticSeen = new Set();
    for (const p of pendingDiagnostics) {
      const d = p.diagnostic;
      const key = d.target + '\u0000' + d.code + '\u0000' + d.message;
      if (diagnosticSeen.has(key)) continue;
      diagnosticSeen.add(key);
      if (lines.has(p.line)) lines.get(p.line).diagnostics.push(d);
      else work(p.work).diagnostics.push(d);
    }

    for (const w of works.values()) {
      if (w.sourceOrder.length) {
        const ordered = [];
        const seen = new Set();
        for (const u of w.sourceOrder) {
          if (!seen.has(u)) { ordered.push(lines.get(u)); seen.add(u); }
        }
        for (const l of w.lines) if (!seen.has(l.urn)) ordered.push(l);
        w.lines = ordered;
      }
      w.lines.forEach((l, index) => {
        l.index = index;
        l.tokens = Array.from(l.tokens.values()).sort((a, b) => a.number - b.number);
        l.candidates.sort((a, b) => Number(a.id.slice(1)) - Number(b.id.slice(1)));
        w.byRef.set(l.ref, l);
      });
    }
    for (const [id, w] of works) if (!w.lines.length) works.delete(id);
    if (conflicts) warnings.push(`${conflicts} differing text ${conflicts === 1 ? 'value was' : 'values were'} found for the same URN; the most recently loaded value is shown.`);
    return { works, lines, candidates, warnings };
  }

  function normalize(text) {
    return String(text || '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/[σςϲ]/g, 'σ');
  }

  function defaultCandidate(l) {
    if (!l.candidates.length) return null;
    const selected = (l.decision?.selected || '').split('|').filter(Boolean);
    for (const u of selected) {
      const c = l.candidates.find(c => c.urn === u);
      if (c) return c;
    }
    return l.candidates.find(c => c.info?.status === 'lowest_cost') || l.candidates[0];
  }

  const api = { parseCEX, buildCorpus, splitCTS, locate, normalize, defaultCandidate };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.HomericCEX = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
