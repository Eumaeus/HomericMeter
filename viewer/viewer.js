(function () {
  'use strict';
  const C = window.HomericCEX;
  const $ = id => document.getElementById(id);
  const LIST_SIZE = 80;

  const state = {
    files: [], corpus: C.buildCorpus([]), work: null, current: null,
    filtered: [], filteredIndex: new Map(), choices: new Map(),
    pinned: null, listPage: 0, busy: false, dataset: 'pilot'
  };

  function el(tag, cls, text) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function button(cls, text, action) {
    const b = el('button', cls, text);
    b.type = 'button';
    if (action) b.addEventListener('click', action);
    return b;
  }

  function option(value, text) {
    const o = el('option', null, text);
    o.value = value;
    return o;
  }

  function human(s) {
    return String(s || '').replace(/_/g, ' ');
  }

  function capitalize(s) {
    s = human(s);
    return s.charAt(0).toUpperCase() + s.slice(1);
  }

  function title(w) {
    return w.title.startsWith('To ') ? 'Hymn to ' + w.title.slice(3) : w.title;
  }

  function work() { return state.corpus.works.get(state.work) || null; }

  function chosen(l) {
    const u = state.choices.get(l.urn);
    return (u && l.candidates.find(c => c.urn === u)) || C.defaultCandidate(l);
  }

  function setStatus(message, error = false) {
    const s = $('status');
    s.textContent = message;
    s.classList.toggle('error-status', error);
    s.hidden = !message;
  }

  function setBusy(busy) {
    state.busy = busy;
    for (const id of ['open-files', 'add-files', 'open-folder', 'restore-pilot']) $(id).disabled = busy;
    document.body.setAttribute('aria-busy', String(busy));
  }

  async function fingerprint(content) {
    if (window.crypto && crypto.subtle) {
      const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(content));
      return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, '0')).join('');
    }
    return null;
  }

  async function decodePilot() {
    if (!window.HOMERIC_PILOT) throw new Error('The bundled pilot data is missing. Keep all files in the viewer folder together.');
    if (!window.DecompressionStream) throw new Error('This browser cannot decompress the bundled pilot. Open the original CEX files with “Open CEX files”.');
    const binary = atob(window.HOMERIC_PILOT);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
    return JSON.parse(await new Response(stream).text());
  }

  const pause = () => new Promise(resolve => setTimeout(resolve, 0));

  async function loadPilot() {
    if (state.busy) return;
    setBusy(true);
    setStatus('Loading bundled pilot data…');
    try {
      await pause();
      const start = performance.now();
      const data = await decodePilot();
      const files = [];
      for (const f of data) {
        const parsed = C.parseCEX(f.content, f.name);
        parsed.fingerprint = await fingerprint(f.content);
        files.push(parsed);
      }
      const corpus = C.buildCorpus(files);
      install(files, corpus, 'replace', 'pilot');
      setStatus(`Bundled pilot loaded: ${corpus.lines.size.toLocaleString()} lines from ${corpus.works.size} poems (${Math.round(performance.now() - start)} ms).`);
    } catch (e) {
      setStatus(e.message, true);
      render();
    } finally {
      setBusy(false);
    }
  }

  async function loadFiles(input, mode) {
    if (state.busy) {
      setStatus('Please wait for the current files to finish loading.', true);
      return;
    }
    const files = Array.from(input || []);
    if (!files.length) return;
    setBusy(true);
    setStatus(`Reading ${files.length} ${files.length === 1 ? 'file' : 'files'}…`);
    try {
      await pause();
      const start = performance.now();
      const combined = mode === 'add' ? state.files.slice() : [];
      const seen = new Set(combined.map(f => f.fingerprint).filter(Boolean));
      const incoming = [];
      let duplicates = 0;
      for (const f of files) {
        const name = f.webkitRelativePath || f.displayName || f.name;
        const buffer = await f.arrayBuffer();
        let content;
        try {
          content = new TextDecoder('utf-8', { fatal: true }).decode(buffer);
        } catch (_) {
          throw new Error(`${name}: the file is not valid UTF-8 text.`);
        }
        const fp = await fingerprint(content);
        if (fp && seen.has(fp)) { duplicates++; continue; }
        if (fp) seen.add(fp);
        const parsed = C.parseCEX(content, name);
        parsed.fingerprint = fp;
        combined.push(parsed);
        incoming.push(parsed);
      }
      const corpus = C.buildCorpus(combined);
      install(combined, corpus, mode, mode === 'add' && state.dataset === 'pilot' ? 'combined' : mode === 'add' ? state.dataset : 'local', incoming);
      const elapsed = Math.round(performance.now() - start);
      let message = `${mode === 'add' ? 'Added' : 'Opened'} ${incoming.length} ${incoming.length === 1 ? 'file' : 'files'}. Showing ${corpus.lines.size.toLocaleString()} lines from ${corpus.works.size} ${corpus.works.size === 1 ? 'poem' : 'poems'} (${elapsed} ms).`;
      if (duplicates) message += ` ${duplicates} duplicate ${duplicates === 1 ? 'file was' : 'files were'} skipped.`;
      if (corpus.warnings.length) message += ` ${corpus.warnings.length} ${corpus.warnings.length === 1 ? 'warning' : 'warnings'}; see Data & files.`;
      setStatus(message);
    } catch (e) {
      setStatus(`Could not load files. ${e.message} The previous data is unchanged.`, true);
    } finally {
      setBusy(false);
    }
  }

  function fileWorks(files) {
    const result = new Set();
    for (const f of files) {
      for (const cat of f.catalogs) {
        const p = C.locate(cat.base + ':1');
        if (p && state.corpus.works.has(p.work)) result.add(p.work);
      }
      if (f.passages.length) {
        const p = C.locate(f.passages[0][0]);
        if (p && state.corpus.works.has(p.work)) result.add(p.work);
      }
      if (!f.catalogs.length && !f.passages.length) {
        const relations = f.citeRelations?.length ? f.citeRelations : f.relations;
        for (const r of relations) {
          const p = [C.locate(r[0]), C.locate(r[2])].find(x => x && state.corpus.works.has(x.work));
          if (p) {
            result.add(p.work);
            break;
          }
        }
      }
    }
    return result;
  }

  function install(files, corpus, mode, dataset, incoming = files) {
    const previousWork = state.work;
    const previousLine = state.current;
    state.files = files;
    state.corpus = corpus;
    state.dataset = dataset;
    state.choices.clear();
    state.pinned = null;

    const ids = Array.from(corpus.works.keys());
    // Present the Iliad first in the bundled collection.
    if (dataset === 'pilot') {
      const iliad = ids.find(id => id.endsWith(':tlg0012.tlg001.allen'));
      if (iliad) {
        ids.splice(ids.indexOf(iliad), 1);
        ids.unshift(iliad);
        const ordered = new Map(ids.map(id => [id, corpus.works.get(id)]));
        corpus.works = ordered;
      }
    }
    const newWorks = fileWorks(incoming);
    if (mode === 'add' && previousWork && corpus.works.has(previousWork) &&
        (newWorks.has(previousWork) || !newWorks.size)) {
      state.work = previousWork;
      state.current = corpus.lines.has(previousLine) ? previousLine : null;
    } else {
      state.work = Array.from(newWorks)[0] || ids[0] || null;
      if (dataset === 'pilot') state.work = ids[0] || null;
      state.current = null;
      resetFilters();
    }
    if (!state.current && work()) state.current = work().lines[0]?.urn || null;
    renderWorkControls();
    renderFiles();
    applyFilters(true);
  }

  function resetFilters() {
    $('search').value = '';
    $('filter').value = 'all';
    $('book-select').value = 'all';
  }

  function bookOf(l) {
    const k = l.ref.lastIndexOf('.');
    return k < 0 ? '' : l.ref.slice(0, k);
  }

  function renderWorkControls() {
    const select = $('work-select');
    select.replaceChildren();
    for (const w of state.corpus.works.values()) {
      select.append(option(w.id, `${title(w)} (${w.lines.length.toLocaleString()})`));
    }
    select.disabled = !state.corpus.works.size;
    if (state.work) select.value = state.work;
    const w = work();
    const oldBook = $('book-select').value;
    const books = new Set();
    if (w) for (const l of w.lines) {
      const b = bookOf(l);
      if (b) books.add(b);
    }
    $('book-select').replaceChildren(option('all', 'All books'));
    for (const b of books) $('book-select').append(option(b, `Book ${b}`));
    $('book-field').hidden = !books.size;
    $('book-select').value = books.has(oldBook) ? oldBook : 'all';
    if (w) {
      const scanned = w.lines.reduce((n, l) => n + (l.candidates.length ? 1 : 0), 0);
      $('work-meta').textContent = `${w.version ? w.version + ' · ' : ''}${scanned.toLocaleString()} scanned`;
      $('footer-license').textContent = `${title(w)} — License: ${Array.from(w.licenses).join(' ; ') || 'Unspecified'}`;
      $('jump').placeholder = books.size ? 'Go to line, e.g. 1.113' : 'Go to line, e.g. 137a';
    } else {
      $('work-meta').textContent = '';
      $('footer-license').textContent = '';
    }
  }

  function renderFiles() {
    const list = $('file-list');
    list.replaceChildren();
    for (const f of state.files) list.append(el('li', null, f.name));
    const warnings = $('warnings');
    warnings.replaceChildren();
    for (const w of state.corpus.warnings) warnings.append(el('p', 'warning-text', w));
  }

  function matchesFilter(l, filter) {
    switch (filter) {
      case 'scanned': return l.candidates.length > 0;
      case 'unscanned': return l.candidates.length === 0;
      case 'multiple': return l.candidates.length > 1;
      case 'tied': return l.decision?.status === 'tied';
      case 'review': return l.candidates.some(c => c.info?.review === 'needs_review');
      default: return true;
    }
  }

  function applyFilters(preserve = true) {
    const w = work();
    const query = $('search').value.trim();
    const normalized = C.normalize(query);
    const filter = $('filter').value;
    const book = $('book-select').value || 'all';
    state.filtered = [];
    if (w) {
      for (const l of w.lines) {
        if (book !== 'all' && bookOf(l) !== book) continue;
        if (!matchesFilter(l, filter)) continue;
        if (query) {
          if (l.search === undefined) {
            l.search = C.normalize((l.text || '') + ' ' + l.tokens.map(t => t.text).join(' '));
          }
          if (l.ref !== query && !l.search.includes(normalized)) continue;
        }
        state.filtered.push(l);
      }
    }
    state.filteredIndex = new Map(state.filtered.map((l, i) => [l.urn, i]));
    if (!preserve || !state.filteredIndex.has(state.current)) {
      state.current = state.filtered[0]?.urn || null;
    }
    state.pinned = null;
    syncListPage();
    render();
  }

  function syncListPage() {
    const i = state.filteredIndex.get(state.current);
    state.listPage = i === undefined ? 0 : Math.floor(i / LIST_SIZE);
  }

  function go(l, scroll = false) {
    if (!l) return;
    state.current = l.urn;
    state.pinned = null;
    $('jump-error').hidden = true;
    syncListPage();
    render();
    if (scroll) {
      const top = $('main').getBoundingClientRect().top;
      if (top < 0) $('main').scrollIntoView({ block: 'start' });
    }
  }

  function viewSize() { return Number($('view-size').value) || 1; }

  function move(direction) {
    const i = state.filteredIndex.get(state.current);
    if (i === undefined) return;
    const size = viewSize();
    let next = i + direction * size;
    if (direction < 0 && next < 0 && i > 0) next = 0;
    if (next < 0 || next >= state.filtered.length) return;
    go(state.filtered[next], true);
  }

  function renderList() {
    const list = $('line-list');
    list.replaceChildren();
    const start = state.listPage * LIST_SIZE;
    const end = Math.min(start + LIST_SIZE, state.filtered.length);
    const currentIndex = state.filteredIndex.get(state.current);
    const visible = new Set();
    if (currentIndex !== undefined) {
      for (const l of state.filtered.slice(currentIndex, currentIndex + viewSize())) visible.add(l.urn);
    }
    for (let i = start; i < end; i++) {
      const l = state.filtered[i];
      const li = el('li');
      const b = button('line-item' + (visible.has(l.urn) ? ' active' : ''), null, () => go(l));
      if (l.urn === state.current) b.setAttribute('aria-current', 'true');
      b.append(el('span', 'line-item-ref', l.ref));
      const text = l.text !== null ? l.text.trim() : l.tokens.map(t => t.text).join(' ');
      const body = el('span', 'line-item-text', text);
      body.lang = 'grc';
      b.append(body);
      if (!l.candidates.length) {
        const mark = el('span', 'line-item-flag', '○');
        mark.title = l.info?.status === 'unscanned' ? 'Unscanned' : 'No analysis loaded';
        b.append(mark);
      }
      li.append(b);
      list.append(li);
    }
    const w = work();
    $('result-count').textContent = w
      ? `${state.filtered.length.toLocaleString()} of ${w.lines.length.toLocaleString()} lines`
      : 'No lines loaded';
    const pages = Math.max(1, Math.ceil(state.filtered.length / LIST_SIZE));
    $('list-page').textContent = `${state.listPage + 1} / ${pages}`;
    $('list-prev').disabled = state.listPage <= 0;
    $('list-next').disabled = state.listPage >= pages - 1;
    const active = list.querySelector('[aria-current="true"]');
    if (active) {
      const lr = list.getBoundingClientRect();
      const ar = active.getBoundingClientRect();
      if (ar.top < lr.top) list.scrollTop -= lr.top - ar.top;
      else if (ar.bottom > lr.bottom) list.scrollTop += ar.bottom - lr.bottom;
    }
  }

  function clusters(text) {
    const result = [];
    for (const ch of Array.from(text)) {
      if (/\p{M}/u.test(ch) && result.length) result[result.length - 1] += ch;
      else result.push(ch);
    }
    return result;
  }

  function comparable(cluster) {
    return cluster.normalize('NFD').replace(/’/g, "'").replace(/…/g, '...').replace(/\s/gu, '');
  }

  // Map the original spelling onto tokens without changing the displayed text.
  function originalSegments(l) {
    const source = clusters(l.text || '');
    if (!l.tokens.length) return source.map(text => ({ text }));
    const tokenChars = [];
    for (const t of l.tokens) {
      for (const p of tokenClusters(t)) {
        for (const ch of Array.from(comparable(p.text))) tokenChars.push({ ch, token: t.urn, start: p.start, end: p.end });
      }
    }
    let k = 0;
    const result = [];
    for (const text of source) {
      const chars = Array.from(comparable(text));
      if (!chars.length) { result.push({ text }); continue; }
      const first = tokenChars[k];
      for (const ch of chars) {
        if (!tokenChars[k] || tokenChars[k].ch !== ch) return [{ text: l.text }];
        k++;
      }
      result.push({ text, token: first.token, start: first.start, end: first.end });
    }
    if (k !== tokenChars.length) return [{ text: l.text }];
    return result;
  }

  function tokenClusters(t) {
    let offset = 1;
    return clusters(t.text).map(text => {
      const length = Array.from(text.normalize('NFD')).length;
      const p = { text, start: offset, end: offset + length - 1 };
      offset += length;
      return p;
    });
  }

  function section(card, label, cls = '') {
    const s = el('section', 'layer ' + cls);
    s.append(el('h3', 'layer-label', label));
    const body = el('div', 'layer-body');
    s.append(body);
    card.append(s);
    return body;
  }

  function linked(tag, cls, type, urn, text) {
    const node = el(tag, cls, text);
    node.dataset.type = type;
    node.dataset.urn = urn;
    node.title = urn;
    return node;
  }

  function boundaryInfo(b, tokens) {
    const left = tokens.get(b.leftToken)?.text || b.leftToken;
    const right = tokens.get(b.rightToken)?.text || b.rightToken;
    const kind = b.rank === 'primary' ? 'Primary caesura' :
      b.kind === 'metrical_diaeresis' ? 'Metrical diaeresis' : 'Caesura';
    let text = `${kind} between ${left} and ${right}.`;
    if (b.crossesSyllable === 'true') text += ' The word boundary differs from the written syllable boundary.';
    return text;
  }

  function boundaryClass(b) {
    return b.rank === 'primary' ? 'primary-break' : b.kind === 'metrical_diaeresis' ? 'diaeresis' : 'caesura';
  }

  function syllableDescription(s) {
    const parts = [`Syllable ${s.text}`, `foot ${s.foot}`, s.quantity === '—' ? 'long' : s.quantity === '˘' ? 'short' : 'quantity unknown'];
    if (s.info) {
      if (s.info.cause && s.info.cause !== s.info.realized) parts.push(human(s.info.cause));
      if (s.info.underlying) parts.push(`underlying quantity: ${s.info.underlying}`);
      if (s.info.final === 'true') parts.push('final syllable');
    }
    return parts.join(' · ');
  }

  function renderLine(l) {
    const w = work();
    const c = chosen(l);
    const card = el('article', 'line-card');
    card.dataset.line = l.urn;
    card.id = 'line-' + l.index;

    const head = el('div', 'line-head');
    const heading = el('div');
    heading.append(el('h2', null, `${title(w)} ${l.ref}`));
    heading.append(el('div', 'citation', l.urn));
    head.append(heading);
    const badges = el('div', 'badges');
    if (c) {
      badges.append(el('span', 'badge good', 'Scanned'));
      if (l.decision?.status === 'tied') badges.append(el('span', 'badge neutral', 'Tied lowest cost'));
      if (c.info?.review === 'needs_review') badges.append(el('span', 'badge review', 'Needs review'));
    } else {
      badges.append(el('span', 'badge review', l.info?.status === 'unscanned' ? 'Unscanned' : 'No analysis loaded'));
    }
    head.append(badges);
    card.append(head);

    const original = section(card, 'Original text');
    const op = el('p', 'original', null);
    op.lang = 'grc';
    if (l.text === null) {
      op.append(el('span', 'muted plain', 'The original line text is not loaded. Add the corresponding source text file to display it.'));
    } else {
      for (const p of originalSegments(l)) {
        if (p.token) {
          const s = linked('span', 'original-part', 'original', p.token, p.text);
          s.dataset.start = p.start;
          s.dataset.end = p.end;
          op.append(s);
        } else op.append(document.createTextNode(p.text));
      }
    }
    original.append(op);

    const tokenBody = section(card, 'Word tokenization');
    const tokens = new Map(l.tokens.map(t => [t.urn, t]));
    if (!l.tokens.length) {
      tokenBody.append(el('p', 'muted', 'No word tokens are loaded. Add the corresponding tokenized CEX file to display them.'));
    } else {
      const row = el('div', 'tokens');
      l.tokens.forEach((t, i) => {
        const b = linked('button', 'token' + (t.kind !== 'word' ? ' nonword' : ''), 'token', t.urn);
        b.type = 'button';
        b.title = `${t.urn} (${t.kind})`;
        b.setAttribute('aria-label', `${t.text}, ${t.kind} token ${t.number}`);
        const word = el('span', 'token-text');
        word.lang = 'grc';
        for (const p of tokenClusters(t)) {
          const s = el('span', 'letter', p.text);
          s.dataset.start = p.start;
          s.dataset.end = p.end;
          word.append(s);
        }
        b.append(word, el('span', 'token-number', t.number || i + 1));
        row.append(b);
      });
      tokenBody.append(row);
    }

    if (!c) {
      const notice = el('div', 'unscanned');
      if (l.info?.status === 'unscanned') {
        notice.append(el('strong', null, 'This line has no metrical scansion.'));
        const reason = l.info.reason || l.decision?.reason;
        notice.append(el('p', null, reason === 'no_valid_hexameter'
          ? 'The scanner found no valid hexameter for this line.'
          : reason ? `Reason: ${human(reason)}.` : 'The analysis file marks this line as unscanned.'));
      } else {
        notice.append(el('strong', null, 'No metrical analysis is loaded for this line.'));
        notice.append(el('p', null, 'Add an analysis.cex file containing this line to display its syllabification and scansion.'));
      }
      card.append(notice);
    } else {
      renderAnalysis(card, l, c, tokens);
    }

    if (l.diagnostics.length) {
      const d = el('div', 'diagnostics');
      for (const item of l.diagnostics) d.append(el('p', null, `${capitalize(item.severity)}: ${item.message}`));
      card.append(d);
    }
    return card;
  }

  function renderAnalysis(card, l, c, tokens) {
    const analysis = section(card, 'Analysis');
    const choices = el('div', 'candidates');
    choices.setAttribute('role', 'group');
    choices.setAttribute('aria-label', `Candidate analyses for line ${l.ref}`);
    const selected = new Set((l.decision?.selected || '').split('|').filter(Boolean));
    for (const candidate of l.candidates) {
      const b = button('candidate' + (candidate === c ? ' selected' : ''), null, () => {
        state.choices.set(l.urn, candidate.urn);
        state.pinned = null;
        const replacement = renderLine(l);
        card.replaceWith(replacement);
        const buttons = replacement.querySelectorAll('.candidate');
        const index = l.candidates.indexOf(candidate);
        if (buttons[index]) buttons[index].focus({ preventScroll: true });
      });
      b.setAttribute('aria-pressed', String(candidate === c));
      b.dataset.candidate = candidate.id;
      b.append(el('strong', null, candidate.id));
      if (candidate.info) {
        b.append(el('span', null, `Cost ${candidate.info.cost}`));
        let label = candidate.info.status === 'lowest_cost' ? 'Lowest cost' : 'Alternative';
        if (l.decision?.status === 'tied' && selected.has(candidate.urn)) label = 'Tied lowest cost';
        b.append(el('span', 'candidate-label', label));
      }
      choices.append(b);
    }
    analysis.append(choices);

    const notes = [];
    if (l.decision?.status === 'tied') notes.push('Several candidates share the lowest cost. Each is retained.');
    if (c.info) {
      const costs = [
        ['correptionCost', 'correption'], ['synizesisCost', 'synizesis'],
        ['fifthFootSpondeeCost', 'fifth-foot spondee'], ['forcedLengtheningCost', 'forced lengthening']
      ].filter(([k]) => Number(c.info[k]) !== 0 && c.info[k] !== undefined)
        .map(([k, label]) => `${label} ${c.info[k]}`);
      if (costs.length) notes.push(`Cost components: ${costs.join(', ')}.`);
      if (c.info.review === 'needs_review') notes.push('This candidate uses forced lengthening and needs review.');
    }
    if (notes.length) analysis.append(el('p', 'analysis-note', notes.join(' ')));

    const syllBody = section(card, 'Syllabification');
    const syll = el('div', 'syllabification');
    syll.lang = 'grc';
    c.syllables.forEach((s, i) => {
      if (i > 0) {
        const same = c.syllables[i - 1].foot === s.foot;
        syll.append(el('span', same ? 'syllable-separator' : 'foot-separator', same ? '·' : '|'));
      }
      const b = linked('button', 'syllable-inline', 'syllable', s.urn, s.text);
      b.type = 'button';
      b.title = syllableDescription(s);
      syll.append(b);
    });
    if (!c.syllables.length) syll.append(el('span', 'muted plain', 'No syllables are available in the loaded files.'));
    syllBody.append(syll);

    const scan = section(card, 'Metrical scansion');
    const boundaries = new Map();
    for (const b of c.boundaries) {
      if (!boundaries.has(b.afterSyllable)) boundaries.set(b.afterSyllable, []);
      boundaries.get(b.afterSyllable).push(b);
    }
    const feet = new Map();
    for (const s of c.syllables) {
      if (!feet.has(s.foot)) feet.set(s.foot, []);
      feet.get(s.foot).push(s);
    }
    const grid = el('div', 'feet');
    for (const [number, syllables] of feet) {
      const foot = el('div', 'foot');
      const pattern = syllables.map(s => s.quantity).join('');
      let kind = '';
      if (number === 6) kind = 'Final foot';
      else if (pattern === '—˘˘') kind = 'Dactyl';
      else if (pattern === '——') kind = 'Spondee';
      const fh = el('div', 'foot-head');
      fh.append(el('span', null, `Foot ${number}`), el('span', 'foot-kind', kind));
      foot.append(fh);
      const body = el('div', 'foot-body');
      for (const s of syllables) {
        const b = linked('button', 'syllable', 'syllable', s.urn);
        b.type = 'button';
        b.title = syllableDescription(s);
        b.setAttribute('aria-label', syllableDescription(s));
        const text = el('span', 'syllable-text', s.text);
        text.lang = 'grc';
        b.append(text, el('span', 'quantity', s.quantity));
        if (s.info?.cause === 'exceptional') b.classList.add('exceptional');
        body.append(b);
        const bs = boundaries.get(s.urn);
        if (bs) {
          const group = el('span', 'boundary-group');
          for (const boundary of bs) {
            const cls = boundaryClass(boundary);
            const symbol = cls === 'primary-break' ? '‖' : cls === 'diaeresis' ? 'D' : 'C';
            const mark = linked('button', 'boundary mark ' + cls, 'boundary', boundary.urn, symbol);
            mark.type = 'button';
            mark.title = boundaryInfo(boundary, tokens);
            mark.setAttribute('aria-label', mark.title);
            if (boundary.crossesSyllable === 'true') mark.append(el('sup', null, '*'));
            group.append(mark);
          }
          body.append(group);
        }
      }
      foot.append(body);
      grid.append(foot);
    }
    scan.append(grid);

    if (c.meter) {
      const meter = el('div', 'meter-summary');
      meter.append(el('span', 'summary-label', 'Recorded meter'), el('code', null, c.meter));
      scan.append(meter);
    }
    if (c.halves.length) {
      const halves = el('div', 'halves');
      halves.append(el('span', 'summary-label', c.halves.length > 1 ? 'Half-lines' : 'Whole line'));
      c.halves.forEach((h, i) => {
        if (i) halves.append(el('span', 'half-divider', '‖'));
        const span = el('span', 'greek', h.text);
        span.lang = 'grc';
        span.title = h.urn;
        halves.append(span);
      });
      scan.append(halves);
    }
    if (c.info?.primaryBreak === 'none') scan.append(el('p', 'muted small', 'This candidate has no primary caesura.'));
    if (c.boundaries.some(b => b.crossesSyllable === 'true')) {
      scan.append(el('p', 'muted small', '* The word boundary differs from the written syllable boundary.'));
    }

    const selection = el('div', 'selection-info');
    selection.setAttribute('aria-live', 'polite');
    card.append(selection);
    updateSelectionInfo(card, null);

    const details = el('div', 'details');
    const bd = el('details');
    bd.append(el('summary', null, `Caesurae and metrical diaereses (${c.boundaries.length})`));
    if (c.boundaries.length) {
      const table = el('table');
      const thead = el('thead');
      const tr = el('tr');
      for (const h of ['Type', 'Between words', 'Position']) tr.append(el('th', null, h));
      thead.append(tr);
      table.append(thead);
      const tbody = el('tbody');
      for (const b of c.boundaries) {
        const row = el('tr');
        const loc = C.locate(b.afterSyllable);
        const type = b.rank === 'primary' ? 'Primary caesura' : b.kind === 'metrical_diaeresis' ? 'Metrical diaeresis' : 'Caesura';
        const first = el('td');
        const btn = linked('button', 'text-button', 'boundary', b.urn, type);
        btn.type = 'button';
        first.append(btn);
        const words = el('td', 'greek', `${tokens.get(b.leftToken)?.text || '?'} | ${tokens.get(b.rightToken)?.text || '?'}`);
        words.lang = 'grc';
        const pos = el('td', null, loc ? `Foot ${loc.foot}, after syllable ${loc.position}` : '');
        if (b.crossesSyllable === 'true') pos.append(el('span', 'muted', ' *'));
        row.append(first, words, pos);
        tbody.append(row);
      }
      table.append(tbody);
      bd.append(table);
    } else bd.append(el('p', 'muted', 'No word boundaries are recorded for this candidate.'));
    details.append(bd);

    const pd = el('details');
    pd.append(el('summary', null, `Metrical phenomena (${c.phenomena.length})`));
    if (c.phenomena.length) {
      const ul = el('ul', 'phenomena');
      for (const p of c.phenomena) {
        const li = el('li');
        const b = linked('button', 'text-button', 'phenomenon', p.urn, capitalize(p.kind));
        b.type = 'button';
        li.append(b, el('span', 'phenomenon-status', human(p.status)));
        const names = (p.tokens || '').split('|').filter(Boolean).map(u => tokens.get(u)?.text || u);
        if (names.length) {
          const n = el('span', 'greek phenomenon-words', names.join(', '));
          n.lang = 'grc';
          li.append(n);
        }
        if (p.explanation) li.append(el('div', 'phenomenon-explanation', p.explanation));
        ul.append(li);
      }
      pd.append(ul);
    } else pd.append(el('p', 'muted', 'No metrical phenomena are recorded for this candidate.'));
    details.append(pd);

    if (c.citeRelations.length) {
      const rd = el('details', 'cite-relations');
      rd.append(el('summary', null, `CITE Relations (${c.citeRelations.length})`));
      let rendered = false;
      rd.addEventListener('toggle', () => {
        if (!rd.open || rendered) return;
        rendered = true;
        const wrapper = el('div', 'relations-scroll');
        const table = el('table');
        const thead = el('thead');
        const tr = el('tr');
        for (const h of ['Subject', 'Relation', 'Object']) tr.append(el('th', null, h));
        thead.append(tr);
        table.append(thead);
        const tbody = el('tbody');
        for (const r of c.citeRelations) {
          const row = el('tr');
          for (const [label, urn, description] of [
            [r.subjectLabel, r.subject, ''],
            [r.label, r.relation, r.description],
            [r.objectLabel, r.object, '']
          ]) {
            const td = el('td');
            td.title = urn;
            td.append(el('div', 'relation-label', label));
            if (description) td.append(el('div', 'muted small', description));
            if (label !== urn) td.append(el('code', 'relation-urn', urn));
            row.append(td);
          }
          tbody.append(row);
        }
        table.append(tbody);
        wrapper.append(table);
        rd.append(wrapper);
      });
      details.append(rd);
    }
    card.append(details);
  }

  function resolveSelection(l, selection) {
    const result = { tokens: new Set(), syllables: new Set(), letters: null, text: '' };
    if (!selection) return result;
    const c = chosen(l);
    const tokens = new Map(l.tokens.map(t => [t.urn, t]));
    const syllables = new Map((c?.syllables || []).map(s => [s.urn, s]));
    const type = selection.type === 'original' ? 'token' : selection.type;

    if (type === 'token') {
      result.tokens.add(selection.urn);
      if (c) for (const s of c.links.get(selection.urn) || []) result.syllables.add(s);
      const t = tokens.get(selection.urn);
      const names = Array.from(result.syllables).map(u => syllables.get(u)?.text || u);
      result.text = `${t?.text || selection.urn} — `;
      if (t && t.kind !== 'word') result.text += `${t.kind}; no metrical syllables.`;
      else if (!c) result.text += 'no metrical analysis is available.';
      else result.text += names.length ? `linked syllables: ${names.join(' · ')}` : 'no linked syllables are loaded.';
    } else if (type === 'syllable' && c) {
      result.syllables.add(selection.urn);
      for (const t of c.reverse.get(selection.urn) || []) result.tokens.add(t);
      result.letters = c.alignments.filter(a => a.syllable === selection.urn);
      const s = syllables.get(selection.urn);
      const names = Array.from(result.tokens).map(u => tokens.get(u)?.text || u);
      result.text = (s ? syllableDescription(s) : selection.urn) + ` — contributing words: ${names.join(', ') || 'none loaded'}`;
    } else if (type === 'boundary' && c) {
      const b = c.boundaries.find(b => b.urn === selection.urn);
      if (b) {
        result.tokens.add(b.leftToken);
        result.tokens.add(b.rightToken);
        result.syllables.add(b.afterSyllable);
        result.text = boundaryInfo(b, tokens);
      }
    } else if (type === 'phenomenon' && c) {
      const p = c.phenomena.find(p => p.urn === selection.urn);
      if (p) {
        for (const t of (p.tokens || '').split('|').filter(Boolean)) result.tokens.add(t);
        for (const s of (p.syllables || '').split('|').filter(Boolean)) result.syllables.add(s);
        result.text = `${capitalize(p.kind)} (${human(p.status)}): ${p.explanation || ''}`;
      }
    }
    return result;
  }

  function updateSelectionInfo(card, selection) {
    const info = card.querySelector('.selection-info');
    if (!info) return;
    const l = state.corpus.lines.get(card.dataset.line);
    info.replaceChildren();
    if (!selection) {
      info.append(el('span', 'muted', 'Select a word or syllable to keep its links highlighted.'));
      return;
    }
    info.append(el('span', null, resolveSelection(l, selection).text));
    if (state.pinned && state.pinned.line === l.urn &&
        state.pinned.type === selection.type && state.pinned.urn === selection.urn) {
      info.append(button('clear-selection', 'Clear selection', clearSelection));
    }
  }

  function highlight(card, selection) {
    const l = state.corpus.lines.get(card.dataset.line);
    if (!l) return;
    const resolved = resolveSelection(l, selection);
    for (const node of card.querySelectorAll('.highlighted, .letter-highlight')) {
      node.classList.remove('highlighted', 'letter-highlight');
    }
    if (selection) {
      const letterMap = new Map();
      if (resolved.letters) {
        for (const a of resolved.letters) {
          if (!letterMap.has(a.token)) letterMap.set(a.token, []);
          letterMap.get(a.token).push(a);
        }
      }
      const overlaps = (node, token) => (letterMap.get(token) || []).some(a =>
        Number(node.dataset.start) <= Number(a.stop) && Number(node.dataset.end) >= Number(a.start));

      for (const node of card.querySelectorAll('[data-type]')) {
        const type = node.dataset.type;
        const urn = node.dataset.urn;
        if (type === 'token' && resolved.tokens.has(urn)) {
          node.classList.add('highlighted');
          for (const letter of node.querySelectorAll('.letter')) {
            if (overlaps(letter, urn)) letter.classList.add('letter-highlight');
          }
        } else if (type === 'original' && resolved.tokens.has(urn)) {
          if (!resolved.letters || !resolved.letters.length || overlaps(node, urn)) node.classList.add('highlighted');
        } else if (type === 'syllable' && resolved.syllables.has(urn)) {
          node.classList.add('highlighted');
        } else if ((type === 'boundary' || type === 'phenomenon') &&
                   selection.type === type && selection.urn === urn) {
          node.classList.add('highlighted');
        }
      }
    }
    updateSelectionInfo(card, selection);
  }

  function clearSelection() {
    state.pinned = null;
    for (const card of document.querySelectorAll('.line-card')) highlight(card, null);
  }

  function selectionFrom(event) {
    const target = event.target.closest('[data-type]');
    const card = target?.closest('.line-card');
    if (!target || !card) return null;
    return { card, selection: { line: card.dataset.line, type: target.dataset.type, urn: target.dataset.urn } };
  }

  function render() {
    renderList();
    const reader = $('reader');
    reader.replaceChildren();
    const i = state.filteredIndex.get(state.current);
    if (i === undefined) {
      const empty = el('div', 'empty');
      if (work()) {
        empty.append(el('h2', null, 'No matching lines'), el('p', null, 'Change the search or filters to see more lines.'));
        empty.append(button('', 'Clear filters', () => { resetFilters(); applyFilters(false); }));
      } else if (state.files.length) {
        empty.append(el('h2', null, 'Add the corresponding text or analysis'));
        empty.append(el('p', null, 'The loaded index files contain links between passages. Use “Add CEX files” to load the corresponding analysis.cex file.'));
      } else {
        empty.append(el('h2', null, 'Open CEX files to begin'));
        empty.append(el('p', null, 'Open local files or restore the bundled pilot from Data & files.'));
      }
      reader.append(empty);
    } else {
      for (const l of state.filtered.slice(i, i + viewSize())) reader.append(renderLine(l));
    }
    $('prev').disabled = i === undefined || i <= 0;
    $('next').disabled = i === undefined || i + viewSize() >= state.filtered.length;
    const size = viewSize();
    $('prev').setAttribute('aria-label', size === 1 ? 'Previous line' : 'Previous lines');
    $('next').setAttribute('aria-label', size === 1 ? 'Next line' : 'Next lines');
  }

  $('open-files').addEventListener('click', () => $('open-input').click());
  $('add-files').addEventListener('click', () => $('add-input').click());
  $('open-folder').addEventListener('click', () => $('folder-input').click());
  $('restore-pilot').addEventListener('click', loadPilot);
  for (const [id, mode] of [['open-input', 'replace'], ['add-input', 'add'], ['folder-input', 'replace']]) {
    $(id).addEventListener('change', event => {
      let files = Array.from(event.target.files);
      event.target.value = '';
      if (id === 'folder-input') {
        files = files.filter(f => /\.cex$/i.test(f.name));
        if (!files.length) { setStatus('The selected folder contains no CEX files. The previous data is unchanged.', true); return; }
      }
      loadFiles(files, mode);
    });
  }

  $('toggle-data').addEventListener('click', () => {
    const panel = $('data-panel');
    panel.hidden = !panel.hidden;
    $('toggle-data').setAttribute('aria-expanded', String(!panel.hidden));
  });
  $('toggle-list').addEventListener('click', () => {
    const browser = $('line-browser');
    const open = browser.classList.toggle('open');
    $('toggle-list').setAttribute('aria-expanded', String(open));
  });

  $('work-select').addEventListener('change', () => {
    state.work = $('work-select').value;
    state.current = null;
    resetFilters();
    $('jump-error').hidden = true;
    renderWorkControls();
    applyFilters(false);
  });
  let searchTimer;
  $('search').addEventListener('input', () => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => applyFilters(true), 120);
  });
  $('filter').addEventListener('change', () => applyFilters(true));
  $('book-select').addEventListener('change', () => applyFilters(true));
  $('view-size').addEventListener('change', () => { state.pinned = null; render(); });
  $('prev').addEventListener('click', () => move(-1));
  $('next').addEventListener('click', () => move(1));
  $('list-prev').addEventListener('click', () => { state.listPage--; renderList(); });
  $('list-next').addEventListener('click', () => { state.listPage++; renderList(); });

  $('jump-form').addEventListener('submit', event => {
    event.preventDefault();
    const value = $('jump').value.trim();
    const error = $('jump-error');
    let target = null;
    if (value.startsWith('urn:cts:')) {
      const loc = C.locate(value);
      if (loc) target = state.corpus.lines.get(loc.line);
    } else if (work()) target = work().byRef.get(value);
    if (!target) {
      error.textContent = value ? `Line ${value} is not loaded in ${value.startsWith('urn:cts:') ? 'the current data' : title(work() || { title: 'this poem' })}.` : 'Enter a line number or CTS URN.';
      error.hidden = false;
      return;
    }
    if (target.work !== state.work) {
      state.work = target.work;
      resetFilters();
      renderWorkControls();
      state.current = target.urn;
      applyFilters(true);
    } else if (!state.filteredIndex.has(target.urn)) {
      resetFilters();
      state.current = target.urn;
      applyFilters(true);
    }
    $('jump').value = '';
    go(target);
  });

  const reader = $('reader');
  reader.addEventListener('pointerover', event => {
    if (event.pointerType === 'touch') return;
    const found = selectionFrom(event);
    if (found) highlight(found.card, found.selection);
  });
  reader.addEventListener('pointerout', event => {
    const found = selectionFrom(event);
    if (!found) return;
    const related = event.relatedTarget?.closest?.('[data-type]');
    if (related && related.closest('.line-card') === found.card &&
        related.dataset.type === found.selection.type && related.dataset.urn === found.selection.urn) return;
    const pinned = state.pinned?.line === found.card.dataset.line ? state.pinned : null;
    highlight(found.card, pinned);
  });
  reader.addEventListener('click', event => {
    const found = selectionFrom(event);
    if (!found) return;
    const previous = state.pinned;
    clearSelection();
    if (previous && previous.line === found.selection.line &&
        previous.type === found.selection.type && previous.urn === found.selection.urn) return;
    state.pinned = found.selection;
    highlight(found.card, state.pinned);
  });
  reader.addEventListener('focusin', event => {
    const found = selectionFrom(event);
    if (found) highlight(found.card, found.selection);
  });
  reader.addEventListener('focusout', event => {
    const found = selectionFrom(event);
    if (found) {
      const pinned = state.pinned?.line === found.card.dataset.line ? state.pinned : null;
      highlight(found.card, pinned);
    }
  });

  document.addEventListener('keydown', event => {
    if (event.key === 'Escape') { clearSelection(); return; }
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    if (event.target.closest('input, select, textarea, summary, [contenteditable="true"]')) return;
    if (event.key === 'ArrowLeft') { event.preventDefault(); move(-1); }
    if (event.key === 'ArrowRight') { event.preventDefault(); move(1); }
  });

  let dragDepth = 0;
  document.addEventListener('dragenter', event => {
    if (!Array.from(event.dataTransfer?.types || []).includes('Files')) return;
    event.preventDefault();
    dragDepth++;
    $('drop-message').textContent = $('drop-mode').value === 'add'
      ? 'Drop CEX files or folders to add them to the current data'
      : 'Drop CEX files or folders to replace the current data';
    $('drop-overlay').hidden = false;
  });
  document.addEventListener('dragover', event => { event.preventDefault(); });
  document.addEventListener('dragleave', () => {
    dragDepth = Math.max(0, dragDepth - 1);
    if (!dragDepth) $('drop-overlay').hidden = true;
  });

  function entryFile(entry) {
    return new Promise((resolve, reject) => entry.file(resolve, reject));
  }

  async function collectEntry(entry, path, output) {
    if (entry.isFile) {
      if (/\.cex$/i.test(entry.name)) {
        const file = await entryFile(entry);
        file.displayName = path + entry.name;
        output.push(file);
      }
    } else if (entry.isDirectory) {
      const reader = entry.createReader();
      while (true) {
        const batch = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
        if (!batch.length) break;
        for (const child of batch) await collectEntry(child, path + entry.name + '/', output);
      }
    }
  }

  document.addEventListener('drop', async event => {
    event.preventDefault();
    dragDepth = 0;
    $('drop-overlay').hidden = true;
    const mode = $('drop-mode').value;
    try {
      const items = Array.from(event.dataTransfer.items || []);
      const entries = items.filter(i => i.kind === 'file').map(i => i.webkitGetAsEntry ? i.webkitGetAsEntry() : null);
      let files;
      if (entries.length && entries.every(Boolean)) {
        files = [];
        for (const entry of entries) await collectEntry(entry, '', files);
      } else {
        files = Array.from(event.dataTransfer.files || []).filter(f => /\.cex$/i.test(f.name));
      }
      if (!files.length) {
        setStatus('No CEX files were dropped. The previous data is unchanged.', true);
        return;
      }
      await loadFiles(files, mode);
    } catch (e) {
      setStatus(`Could not read dropped files. ${e.message}`, true);
    }
  });

  loadPilot();
})();
