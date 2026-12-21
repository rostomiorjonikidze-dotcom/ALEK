// მონაცემები: Supabase (ავტორიზებული მშობლისთვის) ან ამ მოწყობილობაზე (სტუმრისთვის).
// ბავშვის შესახებ ვინახავთ მხოლოდ მეტსახელს და კლასს (მონაცემთა მინიმიზაცია).
export const SUPABASE_URL = "https://aqjpznneffqhpbiydejv.supabase.co";
export const SUPABASE_KEY = "sb_publishable_6a8GXODrbFflbobdSfVLEw_OS3viQld";
export const CONSENT_VERSION = "2026-12-21";

const LS = {
  get(k, d) { try { return JSON.parse(localStorage.getItem("mimo." + k)) ?? d; } catch (e) { return d; } },
  set(k, v) { try { localStorage.setItem("mimo." + k, JSON.stringify(v)); } catch (e) { /* quota */ } },
  del(k) { localStorage.removeItem("mimo." + k); },
};

export function isoWeek(d = new Date()) {
  const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
  const day = t.getUTCDay() || 7;
  t.setUTCDate(t.getUTCDate() + 4 - day);
  const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
  return `${t.getUTCFullYear()}-W${String(Math.ceil(((t - y0) / 86400000 + 1) / 7)).padStart(2, "0")}`;
}

async function sha256(s) {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

class Store {
  constructor() {
    this.sb = null;
    this.user = null;
    this.profile = null;
    this.children = [];
    this.settings = { calendar: null, subjects: null, tutors: { disabled: [] }, ai: { remote_enabled: false } };
    this.listeners = new Set();
    this.ready = this.init();
  }
  on(fn) { this.listeners.add(fn); return () => this.listeners.delete(fn); }
  emit() { this.listeners.forEach((f) => f(this)); }

  async init() {
    if (window.supabase?.createClient) {
      this.sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, { auth: { persistSession: true, autoRefreshToken: true, storageKey: "mimo-auth" } });
      this.sb.auth.onAuthStateChange((_e, session) => { this.user = session?.user || null; this.loadProfile().then(() => this.emit()); });
      const { data } = await this.sb.auth.getSession();
      this.user = data.session?.user || null;
      await Promise.all([this.loadProfile(), this.loadSettings()]);
    }
    this.emit();
  }

  get online() { return !!(this.sb && this.user && this.profile); }
  get isAdmin() { return this.profile?.role === "admin"; }

  async loadSettings() {
    if (!this.sb) return;
    const { data } = await this.sb.from("mimo_settings").select("key,value");
    for (const r of data || []) this.settings[r.key] = r.value;
  }
  async saveSetting(key, value) {
    const { error } = await this.sb.from("mimo_settings").upsert({ key, value, updated_at: new Date().toISOString() });
    if (error) throw error;
    this.settings[key] = value;
    await this.audit("setting:" + key, value);
  }

  async loadProfile() {
    this.profile = null; this.children = [];
    if (!this.sb || !this.user) return;
    const { data } = await this.sb.from("mimo_profiles").select("*").eq("id", this.user.id).maybeSingle();
    this.profile = data || null;
    if (this.profile) {
      const { data: ch } = await this.sb.from("mimo_children").select("*").eq("parent_id", this.user.id).order("created_at");
      this.children = ch || [];
    }
  }

  // ---------- auth ----------
  async signUp({ email, password, name }) {
    const { data, error } = await this.sb.auth.signUp({ email, password, options: { emailRedirectTo: location.origin + "/#/login", data: { mimo_name: name } } });
    if (error) throw error;
    return data;
  }
  async signIn({ email, password }) {
    const { error } = await this.sb.auth.signInWithPassword({ email, password });
    if (error) throw error;
    await this.loadProfile();
    if (this.profile) await this.sb.rpc("mimo_claim_admin").then(() => this.loadProfile());
    this.emit();
  }
  async createProfile({ name }) {
    const { error } = await this.sb.from("mimo_profiles").insert({ id: this.user.id, display_name: name, consent_version: CONSENT_VERSION, role: "parent" });
    if (error) throw error;
    await this.sb.rpc("mimo_claim_admin");
    await this.loadProfile();
    this.emit();
  }
  async signOut() { await this.sb.auth.signOut(); this.user = null; this.profile = null; this.children = []; LS.del("activeChild"); this.emit(); }
  async resetPassword(email) { const { error } = await this.sb.auth.resetPasswordForEmail(email, { redirectTo: location.origin + "/#/login" }); if (error) throw error; }

  async setPin(pin) {
    const h = await sha256("mimo:" + this.user.id + ":" + pin);
    const { error } = await this.sb.from("mimo_profiles").update({ pin_hash: h }).eq("id", this.user.id);
    if (error) throw error;
    this.profile.pin_hash = h;
  }
  async checkPin(pin) {
    if (!this.profile?.pin_hash) return true;
    return (await sha256("mimo:" + this.user.id + ":" + pin)) === this.profile.pin_hash;
  }

  // ---------- children ----------
  async addChild({ nickname, grade, tutor }) {
    const { data, error } = await this.sb.from("mimo_children").insert({ parent_id: this.user.id, nickname, grade, tutor }).select().single();
    if (error) throw error;
    this.children.push(data); this.emit();
    return data;
  }
  async updateChild(id, patch) {
    const { error } = await this.sb.from("mimo_children").update(patch).eq("id", id);
    if (error) throw error;
    Object.assign(this.children.find((c) => c.id === id) || {}, patch); this.emit();
  }
  async deleteChild(id) {
    const { error } = await this.sb.from("mimo_children").delete().eq("id", id);
    if (error) throw error;
    this.children = this.children.filter((c) => c.id !== id);
    if (LS.get("activeChild") === id) LS.del("activeChild");
    this.emit();
  }
  async deleteAccount() {
    const { error } = await this.sb.from("mimo_profiles").delete().eq("id", this.user.id);
    if (error) throw error;
    await this.signOut();
  }

  // აქტიური მოსწავლე (ბავშვის რეჟიმი). სტუმარს აქვს ერთი ადგილობრივი პროფილი.
  get activeChild() {
    if (this.online) { const id = LS.get("activeChild"); return this.children.find((c) => c.id === id) || null; }
    return LS.get("guest", null);
  }
  setActiveChild(id) { LS.set("activeChild", id); this.emit(); }
  setGuest(g) { LS.set("guest", g); this.emit(); }

  // ---------- progress ----------
  async startSession(lesson) {
    const ch = this.activeChild;
    const rec = { lesson_id: lesson.id, subject: lesson.subject, grade: lesson.grade, day: new Date().toISOString().slice(0, 10), started_at: new Date().toISOString(), duration_sec: 0, completed: false };
    if (this.online && ch) {
      const { data, error } = await this.sb.from("mimo_sessions").insert({ ...rec, child_id: ch.id }).select("id").single();
      if (!error) return { id: data.id, t0: Date.now(), remote: true };
    }
    const list = LS.get("sessions", []);
    const id = "l" + Date.now();
    list.push({ ...rec, id });
    LS.set("sessions", list.slice(-2000));
    return { id, t0: Date.now(), remote: false };
  }
  async endSession(s, completed) {
    if (!s) return;
    const duration_sec = Math.round((Date.now() - s.t0) / 1000);
    if (s.remote) await this.sb.from("mimo_sessions").update({ duration_sec, completed }).eq("id", s.id);
    else { const list = LS.get("sessions", []); const r = list.find((x) => x.id === s.id); if (r) { r.duration_sec = duration_sec; r.completed = r.completed || completed; } LS.set("sessions", list); }
  }
  async saveResult({ lesson, kind, score, total, weak = [] }) {
    const rec = { lesson_id: lesson.id, subject: lesson.subject, kind, score, total, weak_skills: [...new Set(weak)], week: isoWeek(), created_at: new Date().toISOString() };
    const ch = this.activeChild;
    if (this.online && ch) {
      const { error } = await this.sb.from("mimo_results").insert({ ...rec, child_id: ch.id });
      if (!error) return true;
    }
    const list = LS.get("results", []);
    list.push(rec); LS.set("results", list.slice(-3000));
    return false;
  }
  async logQuestion(lesson, q) {
    const ch = this.activeChild;
    if (this.online && ch) await this.sb.from("mimo_questions").insert({ child_id: ch.id, lesson_id: lesson?.id, question: q.slice(0, 500) });
  }
  async progress(childId) {
    if (this.online && childId) {
      const [s, r] = await Promise.all([
        this.sb.from("mimo_sessions").select("*").eq("child_id", childId).order("started_at", { ascending: false }).limit(1000),
        this.sb.from("mimo_results").select("*").eq("child_id", childId).order("created_at", { ascending: false }).limit(2000),
      ]);
      return { sessions: s.data || [], results: r.data || [] };
    }
    return { sessions: LS.get("sessions", []).slice().reverse(), results: LS.get("results", []).slice().reverse() };
  }
  async exportAll() {
    const out = { exported_at: new Date().toISOString(), profile: this.profile, children: [] };
    for (const c of this.children) out.children.push({ ...c, ...(await this.progress(c.id)) });
    if (!this.online) out.local = { guest: LS.get("guest"), sessions: LS.get("sessions", []), results: LS.get("results", []) };
    return out;
  }
  clearLocal() { ["sessions", "results", "guest", "activeChild"].forEach(LS.del); this.emit(); }

  // ---------- custom lessons ----------
  async listCustomLessons() {
    if (!this.sb) return LS.get("custom", []);
    const { data } = await this.sb.from("mimo_custom_lessons").select("id,title,grade,subject,published,owner_id,created_at,data").order("created_at", { ascending: false });
    return [...(data || []), ...LS.get("custom", [])];
  }
  async saveCustomLesson(lesson, { publish = false } = {}) {
    if (this.online) {
      const { data, error } = await this.sb.from("mimo_custom_lessons").insert({ owner_id: this.user.id, title: lesson.title, grade: lesson.grade, subject: lesson.subject, data: lesson, published: publish && this.isAdmin }).select("id").single();
      if (error) throw error;
      return data.id;
    }
    const list = LS.get("custom", []);
    const id = "local-" + Date.now();
    list.unshift({ id, title: lesson.title, grade: lesson.grade, subject: lesson.subject, data: { ...lesson, id }, published: false });
    LS.set("custom", list.slice(0, 30));
    return id;
  }
  async getCustomLesson(id) {
    const local = LS.get("custom", []).find((l) => l.id === id);
    if (local) return local.data;
    if (!this.sb) return null;
    const { data } = await this.sb.from("mimo_custom_lessons").select("data,id").eq("id", id).maybeSingle();
    return data ? { ...data.data, id: "custom-" + data.id } : null;
  }
  async deleteCustomLesson(id) {
    if (String(id).startsWith("local-")) { LS.set("custom", LS.get("custom", []).filter((l) => l.id !== id)); return; }
    const { error } = await this.sb.from("mimo_custom_lessons").delete().eq("id", id);
    if (error) throw error;
  }
  async setLessonPublished(id, published) {
    const { error } = await this.sb.from("mimo_custom_lessons").update({ published }).eq("id", id);
    if (error) throw error;
  }

  // ---------- admin ----------
  async adminUsers() { const { data, error } = await this.sb.rpc("mimo_admin_users"); if (error) throw error; return data; }
  async adminSetUser(id, patch) { const { error } = await this.sb.from("mimo_profiles").update(patch).eq("id", id); if (error) throw error; await this.audit("user:update", { id, ...patch }); }
  async adminQuestions() { const { data } = await this.sb.from("mimo_questions").select("*").order("created_at", { ascending: false }).limit(200); return data || []; }
  async adminStats() {
    const q = (t) => this.sb.from(t).select("*", { count: "exact", head: true });
    const [c, s, r, l] = await Promise.all([q("mimo_children"), q("mimo_sessions"), q("mimo_results"), q("mimo_custom_lessons")]);
    return { children: c.count || 0, sessions: s.count || 0, results: r.count || 0, lessons: l.count || 0 };
  }
  async adminAudit() { const { data } = await this.sb.from("mimo_audit").select("*").order("created_at", { ascending: false }).limit(100); return data || []; }
  async audit(action, detail) { if (this.online) await this.sb.from("mimo_audit").insert({ actor: this.user.id, action, detail }); }
}

export const store = new Store();
