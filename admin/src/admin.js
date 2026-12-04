import { initializeApp } from 'firebase/app';
import { getAuth, onAuthStateChanged, signInWithEmailAndPassword, signOut } from 'firebase/auth';
import {
  getFirestore, doc, getDoc, getDocs, setDoc, updateDoc, deleteField, collection, query, where, limit,
  writeBatch, Timestamp, serverTimestamp,
} from 'firebase/firestore';
import { getStorage, ref as sref, uploadBytes, getDownloadURL } from 'firebase/storage';
import { getFunctions, httpsCallable } from 'firebase/functions';

const fb = initializeApp(window.FB_CONFIG);
const auth = getAuth(fb);
const db = getFirestore(fb);
const storage = getStorage(fb);
const fns = getFunctions(fb, window.FB_REGION || 'asia-south1');

const $app = document.getElementById('app');
const S = { view: 'payments', flash: '', err: false, cfg: {}, ctype: 'qa', cur: null, items: [], modules: [] };
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmt = (t) => (t && t.toDate ? t.toDate().toLocaleString('en-IN', { dateStyle: 'medium', timeStyle: 'short' }) : '–');
const fmtD = (t) => (t && t.toDate ? t.toDate().toLocaleDateString('en-IN', { dateStyle: 'medium' }) : 'No expiry');

function flash(msg, err = false) { S.flash = msg; S.err = err; }
async function guard(fn) {
  try { await fn(); } catch (e) { console.error(e); flash(e.message || String(e), true); }
  render();
}

// ------------------------------------------------------------------ auth
onAuthStateChanged(auth, async (u) => {
  if (!u) return renderLogin();
  const a = await getDoc(doc(db, 'admins', u.uid)).catch(() => null);
  if (!a || !a.exists()) {
    $app.innerHTML = `<div class="login card"><h1>No admin access</h1><p class="muted">Signed in as ${esc(u.email)} (uid <span class="mono">${esc(u.uid)}</span>). Add this uid to the <b>admins</b> collection in the Firebase console, then reload.</p><button class="btn ghost" id="out">Sign out</button></div>`;
    document.getElementById('out').onclick = () => signOut(auth);
    return;
  }
  await loadConfig();
  render();
});

function renderLogin() {
  $app.innerHTML = `<form class="login card" id="f"><h1>Admin sign-in</h1>
    <label for="em">Email</label><input id="em" type="email" autocomplete="username" required>
    <div style="height:12px"></div><label for="pw">Password</label><input id="pw" type="password" autocomplete="current-password" required>
    <div style="height:16px"></div><button class="btn" style="width:100%">Sign in</button><p id="le" class="muted"></p></form>`;
  document.getElementById('f').onsubmit = async (e) => {
    e.preventDefault();
    try { await signInWithEmailAndPassword(auth, document.getElementById('em').value.trim(), document.getElementById('pw').value); }
    catch (err) { document.getElementById('le').textContent = 'Sign-in failed: ' + err.code; }
  };
}

async function loadConfig() {
  const s = await getDoc(doc(db, 'config', 'app'));
  S.cfg = s.data() || {};
}

// ------------------------------------------------------------------ shell
const NAV = [['payments', 'Payments to verify'], ['moves', 'Phone moves'], ['subs', 'Subscribers'], ['content', 'Content'], ['history', 'Versions'], ['settings', 'App settings']];

async function render() {
  const main = await VIEWS[S.view]();
  $app.innerHTML = `<div class="wrap"><aside><h2>${esc(S.cfg.appName || 'App')} · Admin</h2>
    ${NAV.map(([k, l]) => `<button data-nav="${k}" class="${S.view === k ? 'on' : ''}">${l}</button>`).join('')}
    <div class="foot">${esc(auth.currentUser?.email || '')}<br><button data-act="logout" style="padding:6px 0">Sign out</button></div></aside>
    <main>${S.flash ? `<div class="flash ${S.err ? 'err' : ''}">${esc(S.flash)}</div>` : ''}${main}</main></div>`;
  S.flash = '';
}

$app.addEventListener('click', (e) => {
  const t = e.target.closest('[data-nav],[data-act]');
  if (!t) return;
  if (t.dataset.nav) { S.view = t.dataset.nav; S.cur = null; return render(); }
  const fn = ACTIONS[t.dataset.act];
  if (fn) guard(() => fn(t.dataset));
});

// ------------------------------------------------------------------ views
const VIEWS = {
  async payments() {
    const snap = await getDocs(query(collection(db, 'users'), where('status', '==', 'pending')));
    const rows = snap.docs.map((d) => ({ id: d.id, ...d.data() }))
      .sort((a, b) => (a.submittedAt?.toMillis?.() || 0) - (b.submittedAt?.toMillis?.() || 0));
    const months = Number(S.cfg.validityMonths ?? 12);
    return `<h1>Payments to verify</h1><p class="muted">Match each UTR and amount (₹${esc(S.cfg.price || '?')}) with your bank statement, then Activate. Validity on activation: ${months === 0 ? 'lifetime' : months + ' months'}.</p>
    ${rows.length ? `<div class="tablebox"><table><thead><tr><th>NAME</th><th>MOBILE</th><th>UTR</th><th>PHONE MODEL</th><th>SUBMITTED</th><th>ACTION</th></tr></thead><tbody>
    ${rows.map((r) => `<tr><td><b>${esc(r.name)}</b></td><td>${esc(r.phone)}</td><td class="mono">${esc(r.utr)}</td><td>${esc(r.deviceModel)}</td><td class="muted">${fmt(r.submittedAt)}</td>
      <td><div class="row"><button class="btn" data-act="activate" data-id="${r.id}">Activate</button><button class="btn warn" data-act="reject" data-id="${r.id}">Reject</button></div></td></tr>`).join('')}
    </tbody></table></div>` : '<div class="card muted">No payments waiting.</div>'}`;
  },

  async moves() {
    const snap = await getDocs(query(collection(db, 'users'), where('moveRequest', '!=', null)));
    const days = Number(S.cfg.moveDays ?? 30);
    const rows = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
    return `<h1>Phone move requests</h1><p class="muted">Approving moves the subscription to the new phone; the old phone stops working at once. Policy: one move every ${days} days.</p>
    ${rows.length ? rows.map((r) => {
      const last = r.lastMoveAt?.toMillis?.();
      const tooSoon = last && Date.now() - last < days * 86400000;
      return `<div class="card"><b>${esc(r.name || '(no name)')}</b> · ${esc(r.phone)} · <span class="pill ${r.status === 'active' ? '' : 'grey'}">${esc(r.status)}</span>
      <p class="muted">Current phone: ${esc(r.deviceModel || '–')} (since ${fmt(r.boundAt)}).<br>New phone: <b>${esc(r.moveRequest.model)}</b>, requested ${fmt(r.moveRequest.at)}.<br>
      Last move: ${last ? fmt(r.lastMoveAt) : 'never'}${tooSoon ? ' – <b style="color:#9A3412">within the policy period</b>' : ''}</p>
      <div class="row"><button class="btn" data-act="approveMove" data-id="${r.id}">Approve move</button><button class="btn ghost" data-act="declineMove" data-id="${r.id}">Decline</button></div></div>`;
    }).join('') : '<div class="card muted">No requests.</div>'}`;
  },

  async subs() {
    let rows = [];
    const q = (S.search || '').replace(/\D/g, '');
    if (q.length === 10) {
      const s = await getDocs(query(collection(db, 'users'), where('phone', '==', '+91' + q)));
      rows = s.docs.map((d) => ({ id: d.id, ...d.data() }));
    } else {
      const s = await getDocs(query(collection(db, 'users'), where('status', 'in', ['active', 'suspended']), limit(200)));
      rows = s.docs.map((d) => ({ id: d.id, ...d.data() }));
    }
    return `<h1>Subscribers</h1>
    <form class="row" style="margin-bottom:14px" onsubmit="event.preventDefault();window.__search(this.q.value)"><input name="q" placeholder="Search by 10-digit mobile" value="${esc(S.search || '')}" style="max-width:280px"><button class="btn ghost">Search</button></form>
    <div class="tablebox"><table><thead><tr><th>NAME</th><th>MOBILE</th><th>STATUS</th><th>EXPIRES</th><th>PHONE</th><th>ACTIONS</th></tr></thead><tbody>
    ${rows.map((r) => `<tr><td><b>${esc(r.name)}</b></td><td>${esc(r.phone)}</td><td><span class="pill ${r.status === 'active' ? '' : 'grey'}">${esc(r.status)}</span></td>
      <td>${fmtD(r.expiresAt)}</td><td>${esc(r.deviceModel || '–')}</td>
      <td><div class="row"><button class="btn ghost" data-act="extend" data-id="${r.id}">+ months</button>
      ${r.status === 'suspended' ? `<button class="btn ghost" data-act="setStatus" data-s="active" data-id="${r.id}">Reactivate</button>` : `<button class="btn warn" data-act="setStatus" data-s="suspended" data-id="${r.id}">Suspend</button>`}
      <button class="btn ghost" data-act="resetDevice" data-id="${r.id}">Reset phone</button></div></td></tr>`).join('') || '<tr><td colspan="6" class="muted">No subscribers found.</td></tr>'}
    </tbody></table></div>`;
  },

  async content() {
    const [ms, is] = await Promise.all([getDocs(collection(db, 'modules')), getDocs(collection(db, 'items'))]);
    S.modules = ms.docs.map((d) => ({ id: d.id, ...d.data() })).sort((a, b) => a.no - b.no);
    S.items = is.docs.map((d) => ({ id: d.id, ...d.data() }));
    const since = S.cfg.lastPublishedAt?.toMillis?.() || 0;
    const drafts = S.items.filter((x) => (x.updatedAt?.toMillis?.() || 0) > since).length
      + S.modules.filter((x) => (x.updatedAt?.toMillis?.() || 0) > since).length;
    const tabs = [['module', 'Modules'], ['lesson', 'Lessons'], ['qa', 'Q&A bank'], ['mcq', 'Practice MCQs']];
    const list = S.ctype === 'module' ? S.modules : S.items.filter((x) => x.type === S.ctype)
      .sort((a, b) => (a.module || 0) - (b.module || 0) || (a.order || 0) - (b.order || 0));
    const cur = S.cur ? (S.ctype === 'module' ? S.modules : S.items).find((x) => x.id === S.cur) : null;
    return `<h1>Content</h1>
    <div class="card row"><span class="pill">Live: v${S.cfg.contentVersion || 0}</span><span class="pill amber">${drafts} unpublished change${drafts === 1 ? '' : 's'}</span>
      <span style="flex:1"></span>
      <label class="btn ghost" style="margin:0">Import JSON<input type="file" accept=".json" style="display:none" onchange="window.__import(this.files[0])"></label>
      <input id="pubnote" placeholder="Note for this version" style="max-width:240px"><button class="btn" data-act="publish">Publish v${(S.cfg.lastPackVersion || 0) + 1}</button></div>
    <div class="row" style="margin-bottom:12px">${tabs.map(([k, l]) => `<button class="btn ${S.ctype === k ? '' : 'ghost'}" data-act="ctype" data-t="${k}">${l}</button>`).join('')}
      <button class="btn amber" data-act="newItem">+ Add</button></div>
    <div class="split"><div class="list">${list.map((x) => `<button class="${x.id === S.cur ? 'on' : ''}" data-act="pick" data-id="${x.id}"><span>${S.ctype === 'module' ? x.no + ' · ' : (x.module ? 'M' + x.module + ' · ' : '')}${esc(x.title || '(untitled)')}</span><span class="pill ${x.visible === false ? 'grey' : ''}">${x.visible === false ? 'Hidden' : 'Shown'}</span></button>`).join('') || '<p class="pad muted">Nothing yet. Use + Add or Import JSON.</p>'}</div>
    <div class="editor">${cur ? editorHtml(cur) : '<div class="card muted">Pick an item to edit, or add a new one.</div>'}</div></div>`;
  },

  async history() {
    const s = await getDocs(collection(db, 'packs'));
    const rows = s.docs.map((d) => d.data()).sort((a, b) => b.v - a.v);
    return `<h1>Content versions</h1><p class="muted">Rolling back makes phones download that version at their next check. Drafts are not affected.</p>
    <div class="tablebox"><table><thead><tr><th>VERSION</th><th>NOTE</th><th>CONTENTS</th><th>PUBLISHED</th><th></th></tr></thead><tbody>
    ${rows.map((r) => `<tr><td><b>v${r.v}</b></td><td>${esc(r.note)}</td><td class="muted">${r.counts ? `${r.counts.modules} modules, ${r.counts.lessons} lessons, ${r.counts.qa} Q&A, ${r.counts.mcq} MCQs` : ''}</td><td class="muted">${fmt(r.publishedAt)}</td>
      <td>${r.v === S.cfg.contentVersion ? '<span class="pill">Live</span>' : `<button class="btn ghost" data-act="rollback" data-v="${r.v}">Make live</button>`}</td></tr>`).join('') || '<tr><td colspan="5" class="muted">Nothing published yet.</td></tr>'}
    </tbody></table></div>`;
  },

  async settings() {
    const c = S.cfg;
    const f = (id, label, val, extra = '') => `<div><label for="${id}">${label}</label><input id="${id}" value="${esc(val ?? '')}" ${extra}></div>`;
    return `<h1>App settings</h1><p class="muted">Saved settings reach every phone at its next online check. The name and icon on the phone's home screen need a new app build.</p>
    <div class="card grid2">
      ${f('appName', 'App name inside the app', c.appName)}
      ${f('price', 'Subscription price (₹)', c.price, 'inputmode="numeric"')}
      <div><label for="validityMonths">Validity</label><select id="validityMonths">${[[12, '12 months'], [6, '6 months'], [24, '24 months'], [0, 'Lifetime on one phone']].map(([v, l]) => `<option value="${v}" ${Number(c.validityMonths ?? 12) === v ? 'selected' : ''}>${l}</option>`).join('')}</select></div>
      ${f('upiId', 'UPI ID shown under the QR', c.upiId)}
      ${f('support', 'Support WhatsApp / phone', c.support)}
      ${f('notice', 'Notice on payment screen', c.notice)}
      ${f('moveDays', 'Days between phone moves', c.moveDays ?? 30, 'inputmode="numeric"')}
      ${f('offlineDays', 'Days the app works offline', c.offlineDays ?? 7, 'inputmode="numeric"')}
      <div><label>Payment QR image</label><div class="row">${c.qrUrl ? `<img src="${esc(c.qrUrl)}" alt="Current QR" style="width:72px;height:72px;object-fit:contain;border:1px solid #DCE6E3;border-radius:8px">` : '<span class="muted">None yet</span>'}
        <label class="btn ghost" style="margin:0">Upload QR<input type="file" accept="image/*" style="display:none" onchange="window.__qr(this.files[0])"></label></div></div>
    </div>
    <div class="card grid2">
      ${f('latestBuild', 'Latest app build number', c.latestBuild ?? 1, 'inputmode="numeric"')}
      ${f('minBuild', 'Minimum allowed build (forces update)', c.minBuild ?? 0, 'inputmode="numeric"')}
      ${f('apkUrl', 'APK download link', c.apkUrl)}
      <div><label>Publish a new APK</label><div class="row"><input id="apkBuild" placeholder="Build number, e.g. 2" inputmode="numeric" style="max-width:160px">
        <label class="btn ghost" style="margin:0">Upload APK<input type="file" accept=".apk" style="display:none" onchange="window.__apk(this.files[0])"></label></div>
        <p class="muted" style="font-size:13px">Uploads the file, sets the download link and the latest build. Phones on older builds see "Update available".</p></div>
      ${f('allowedCertSha256', 'Allowed signing certificate SHA-256 (comma-separated)', (c.allowedCertSha256 || []).join(', '))}
    </div>
    <button class="btn" data-act="saveSettings">Save and publish settings</button>`;
  },
};

function editorHtml(x) {
  const modOpts = (sel) => `<option value="0">–</option>` + S.modules.map((m) => `<option value="${m.no}" ${Number(sel) === m.no ? 'selected' : ''}>${m.no} · ${esc(m.title)}</option>`).join('');
  const vis = `<div><label for="e-vis">Visibility</label><select id="e-vis"><option value="1" ${x.visible !== false ? 'selected' : ''}>Shown</option><option value="0" ${x.visible === false ? 'selected' : ''}>Hidden</option></select></div>`;
  let body = '';
  if (S.ctype === 'module') {
    body = `<div class="grid2"><div><label for="e-no">Module number</label><input id="e-no" inputmode="numeric" value="${esc(x.no)}"></div>${vis}</div>
      <label for="e-title" style="margin-top:12px">Title</label><input id="e-title" value="${esc(x.title)}">
      <div class="grid2" style="margin-top:12px"><div><label for="e-level">Level</label><input id="e-level" value="${esc(x.level)}" placeholder="e.g. Foundations"></div>
        <div><label for="e-hours">Study time</label><input id="e-hours" value="${esc(x.hours)}" placeholder="e.g. ~3 h"></div></div>
      <label for="e-body" style="margin-top:12px">Short summary</label><textarea id="e-body" style="min-height:90px">${esc(x.summary)}</textarea>
      <div class="row" style="margin-top:12px"><span class="muted">${x.htmlPath ? `Interactive page: <span class="mono">${esc(x.htmlPath)}</span>` : 'No interactive page; the app shows this module\'s lessons.'}</span>
        <label class="btn ghost" style="margin:0">${x.htmlPath ? 'Replace' : 'Upload'} module page (.html)<input type="file" accept=".html,.htm" style="display:none" onchange="window.__modhtml(this.files[0])"></label></div>`;
  } else {
    const t = { lesson: ['Lesson title', 'Lesson text (## heading, - bullet, [img:1] for the first image)'], qa: ['Question', 'Answer'], mcq: ['Question', 'Explanation shown after answering'] }[S.ctype];
    body = `<div class="grid2"><div><label for="e-mod">Module</label><select id="e-mod">${modOpts(x.module)}</select></div>${vis}
      <div><label for="e-order">Order</label><input id="e-order" inputmode="numeric" value="${esc(x.order ?? 0)}"></div>
      ${S.ctype === 'qa' ? `<div><label for="e-subject">Subject</label><input id="e-subject" value="${esc(x.subject)}" placeholder="e.g. Processing"></div>
        <div><label for="e-kind">Type</label><select id="e-kind">${[['quick', 'Quick recall'], ['long', 'Descriptive'], ['reason', 'Give reasons'], ['worked', 'Numerical']].map(([k, l]) => `<option value="${k}" ${x.kind === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div>` : ''}
      </div>
      <label for="e-title" style="margin-top:12px">${t[0]}</label><input id="e-title" value="${esc(x.title)}">
      ${S.ctype === 'mcq' ? `<label for="e-opts" style="margin-top:12px">Options, one per line; put * before the correct one</label><textarea id="e-opts" style="min-height:110px">${esc((x.options || []).map((o, i) => (i === x.correct ? '*' : '') + o).join('\n'))}</textarea>` : ''}
      <label for="e-body" style="margin-top:12px">${t[1]}</label><textarea id="e-body">${esc(x.body)}</textarea>
      ${S.ctype === 'lesson' ? `<div class="row" style="margin-top:10px"><span class="muted">${(x.images || []).length} image(s)</span><label class="btn ghost" style="margin:0">Add image<input type="file" accept="image/*" style="display:none" onchange="window.__img(this.files[0])"></label></div>` : ''}`;
  }
  return `<div class="card"><div class="muted" style="font-size:13px;margin-bottom:10px">ID <span class="mono">${esc(x.id)}</span> · last change ${fmt(x.updatedAt)}</div>${body}
    <div class="row" style="margin-top:14px"><button class="btn amber" data-act="save">Save to draft</button></div></div>`;
}

// ------------------------------------------------------------------ actions
const val = (id) => document.getElementById(id)?.value ?? '';
const ACTIONS = {
  logout: () => signOut(auth),
  async activate({ id }) {
    const months = Number(S.cfg.validityMonths ?? 12);
    const exp = months === 0 ? null : (() => { const d = new Date(); d.setMonth(d.getMonth() + months); return Timestamp.fromDate(d); })();
    await updateDoc(doc(db, 'users', id), { status: 'active', activatedAt: serverTimestamp(), expiresAt: exp });
    flash('Activated. The app unlocks on the user\'s phone within seconds.');
  },
  async reject({ id }) {
    if (!confirm('Reject this payment? The user will be asked to check the UTR and resubmit.')) return;
    await updateDoc(doc(db, 'users', id), { status: 'rejected' });
    flash('Rejected.');
  },
  async approveMove({ id }) {
    const s = await getDoc(doc(db, 'users', id));
    const mr = s.data().moveRequest;
    await updateDoc(doc(db, 'users', id), {
      deviceId: mr.deviceId, devicePubKey: mr.publicKey, deviceModel: mr.model, boundAt: serverTimestamp(),
      lastMoveAt: serverTimestamp(), moveRequest: deleteField(),
    });
    flash('Moved. The old phone is locked out; the new phone opens the app by itself.');
  },
  async declineMove({ id }) { await updateDoc(doc(db, 'users', id), { moveRequest: deleteField() }); flash('Declined.'); },
  async extend({ id }) {
    const n = Number(prompt('Add how many months?', '12'));
    if (!n) return;
    const s = await getDoc(doc(db, 'users', id));
    const cur = s.data().expiresAt?.toDate?.();
    const base = cur && cur > new Date() ? cur : new Date();
    base.setMonth(base.getMonth() + n);
    await updateDoc(doc(db, 'users', id), { expiresAt: Timestamp.fromDate(base), status: 'active' });
    flash(`Extended to ${base.toLocaleDateString('en-IN')}.`);
  },
  async setStatus({ id, s }) { await updateDoc(doc(db, 'users', id), { status: s }); flash(s === 'active' ? 'Reactivated.' : 'Suspended. The app stops at the next online check.'); },
  async resetDevice({ id }) {
    if (!confirm('Clear the registered phone? The next phone this user signs in on becomes the registered one.')) return;
    await updateDoc(doc(db, 'users', id), { deviceId: deleteField(), devicePubKey: deleteField(), deviceModel: deleteField(), moveRequest: deleteField() });
    flash('Phone registration cleared.');
  },
  ctype({ t }) { S.ctype = t; S.cur = null; },
  pick({ id }) { S.cur = id; },
  async newItem() {
    if (S.ctype === 'module') {
      const no = Math.max(0, ...S.modules.map((m) => m.no)) + 1;
      await setDoc(doc(db, 'modules', 'm' + String(no).padStart(2, '0')), { no, title: 'New module', summary: '', visible: false, updatedAt: serverTimestamp() });
      S.cur = 'm' + String(no).padStart(2, '0');
    } else {
      const id = S.ctype + '-' + Date.now().toString(36);
      await setDoc(doc(db, 'items', id), { type: S.ctype, module: 0, order: 0, title: '', body: '', visible: false, updatedAt: serverTimestamp(), ...(S.ctype === 'mcq' ? { options: [], correct: 0 } : {}) });
      S.cur = id;
    }
    flash('Added as hidden. Fill it in, set it to Shown and save.');
  },
  async save() {
    const visible = val('e-vis') === '1';
    if (S.ctype === 'module') {
      await updateDoc(doc(db, 'modules', S.cur), { no: Number(val('e-no')), title: val('e-title'), summary: val('e-body'), level: val('e-level'), hours: val('e-hours'), visible, updatedAt: serverTimestamp() });
    } else {
      const data = { title: val('e-title'), body: val('e-body'), module: Number(val('e-mod')), order: Number(val('e-order')) || 0, visible, updatedAt: serverTimestamp() };
      if (S.ctype === 'qa') { data.subject = val('e-subject').trim(); data.kind = val('e-kind'); }
      if (S.ctype === 'mcq') {
        const lines = val('e-opts').split('\n').map((l) => l.trim()).filter(Boolean);
        data.correct = Math.max(0, lines.findIndex((l) => l.startsWith('*')));
        data.options = lines.map((l) => l.replace(/^\*/, '').trim());
      }
      await updateDoc(doc(db, 'items', S.cur), data);
    }
    flash('Saved to draft. Publish to send it to phones.');
  },
  async publish() {
    const note = val('pubnote') || 'Content update';
    if (!confirm('Publish all shown content as a new version?')) return;
    flash('Publishing…');
    const r = await httpsCallable(fns, 'publishPack', { timeout: 300000 })({ note });
    await loadConfig();
    flash(`Published v${r.data.version} (${Math.round(r.data.bytes / 1024)} KB). Phones download it at their next check.`);
  },
  async rollback({ v }) {
    if (!confirm(`Make v${v} the live version?`)) return;
    await setDoc(doc(db, 'config', 'app'), { contentVersion: Number(v) }, { merge: true });
    await loadConfig();
    flash(`v${v} is live again.`);
  },
  async saveSettings() {
    const num = (id) => Number(val(id)) || 0;
    const data = {
      appName: val('appName').trim(), price: val('price').trim(), validityMonths: Number(val('validityMonths')),
      upiId: val('upiId').trim(), support: val('support').trim(), notice: val('notice').trim(),
      moveDays: num('moveDays'), offlineDays: num('offlineDays') || 7,
      latestBuild: num('latestBuild'), minBuild: num('minBuild'), apkUrl: val('apkUrl').trim(),
      allowedCertSha256: val('allowedCertSha256').split(',').map((s) => s.trim()).filter(Boolean),
    };
    await setDoc(doc(db, 'config', 'app'), data, { merge: true });
    await loadConfig();
    flash('Settings saved.');
  },
};

// File inputs and search use small globals because they fire on change/submit.
window.__search = (q) => { S.search = q; render(); };
window.__qr = (file) => guard(async () => {
  if (!file) return;
  const r = sref(storage, `public/qr-${Date.now()}.${(file.name.split('.').pop() || 'png').toLowerCase()}`);
  await uploadBytes(r, file, { contentType: file.type });
  const url = await getDownloadURL(r);
  await setDoc(doc(db, 'config', 'app'), { qrUrl: url }, { merge: true });
  await loadConfig();
  flash('QR updated.');
});
window.__apk = (file) => guard(async () => {
  if (!file) return;
  const build = Number(val('apkBuild'));
  if (!build) throw new Error('Enter the build number of this APK first (shown in the build workflow).');
  flash('Uploading APK…'); render();
  const path = `public/app-build-${build}.apk`;
  await uploadBytes(sref(storage, path), file, { contentType: 'application/vnd.android.package-archive' });
  const url = await getDownloadURL(sref(storage, path));
  await setDoc(doc(db, 'config', 'app'), { apkUrl: url, latestBuild: build }, { merge: true });
  await loadConfig();
  flash(`APK build ${build} published. Set "Minimum allowed build" to ${build} only if older versions must stop working.`);
});
window.__img = (file) => guard(async () => {
  if (!file || !S.cur) return;
  if (file.size > 400 * 1024) throw new Error('Please use images under 400 KB (compress before upload).');
  const path = `media/${S.cur}-${Date.now()}.${(file.name.split('.').pop() || 'jpg').toLowerCase()}`;
  await uploadBytes(sref(storage, path), file, { contentType: file.type });
  const item = S.items.find((x) => x.id === S.cur);
  const images = [...(item.images || []), path];
  await updateDoc(doc(db, 'items', S.cur), { images, updatedAt: serverTimestamp() });
  flash(`Image added. Put [img:${images.length}] on its own line in the lesson text where it should appear.`);
});
async function putModuleHtml(no, html) {
  const path = `modules/m${String(no).padStart(2, '0')}.html`;
  await uploadBytes(sref(storage, path), new Blob([html], { type: 'text/html' }), { contentType: 'text/html' });
  return path;
}
window.__modhtml = (file) => guard(async () => {
  if (!file || !S.cur) return;
  const m = S.modules.find((x) => x.id === S.cur);
  const htmlPath = await putModuleHtml(m.no, await file.text());
  await updateDoc(doc(db, 'modules', S.cur), { htmlPath, updatedAt: serverTimestamp() });
  flash('Module page uploaded. Publish to send it to phones.');
});
window.__import = (file) => guard(async () => {
  if (!file) return;
  flash('Importing…'); render();
  const data = JSON.parse(await file.text());
  const ops = [];
  for (const m of data.modules || []) {
    const d = { no: m.no, title: m.title, summary: m.summary || '', level: m.level || '', hours: m.hours || '', visible: m.visible !== false };
    if (m.html) d.htmlPath = await putModuleHtml(m.no, m.html);
    ops.push([doc(db, 'modules', 'm' + String(m.no).padStart(2, '0')), d]);
  }
  for (const it of data.items || []) ops.push([doc(db, 'items', it.id), { ...it, visible: it.visible !== false }]);
  (data.qa || []).forEach((x, i) => ops.push([doc(db, 'items', x.id), {
    type: 'qa', module: x.module || 0, subject: x.subject || '', kind: x.kind || 'long', title: x.q, body: x.a, order: i, visible: true,
  }]));
  (data.mcq || []).forEach((x, i) => ops.push([doc(db, 'items', x.id), {
    type: 'mcq', module: x.module || 0, title: x.q, options: x.o || x.options || [], correct: x.a ?? x.correct ?? 0, body: x.e || x.why || '', order: i, visible: true,
  }]));
  for (let i = 0; i < ops.length; i += 400) {
    const b = writeBatch(db);
    for (const [r, d] of ops.slice(i, i + 400)) b.set(r, { ...d, updatedAt: serverTimestamp() }, { merge: true });
    await b.commit();
  }
  flash(`Imported ${ops.length} records as draft. Review, then Publish.`);
});
