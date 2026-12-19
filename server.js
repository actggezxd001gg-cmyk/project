const http = require("http");
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const root = __dirname;
const port = Number(process.env.PORT || 8765);
const dataDir = process.env.DATA_DIR || path.join(root, "data");
const dataFile = path.join(dataDir, "nextstep.json");
fs.mkdirSync(dataDir, { recursive: true });

function loadData() {
  try { return JSON.parse(fs.readFileSync(dataFile, "utf8")); }
  catch { return { users: [], profiles: {}, jobRecords: [] }; }
}
let data = loadData();
if (!Array.isArray(data.users)) data.users = [];

function saveData() {
  fs.writeFileSync(dataFile, JSON.stringify(data));
}

function hashPassword(password, salt = crypto.randomBytes(16).toString("hex")) {
  return { salt, hash: crypto.scryptSync(password, salt, 64).toString("hex") };
}

function verifyPassword(password, user) {
  if (!user.passwordSalt || !user.passwordHash) return false;
  return crypto.timingSafeEqual(
    Buffer.from(user.passwordHash, "hex"),
    crypto.scryptSync(password, user.passwordSalt, 64)
  );
}

const adminEmail = (process.env.ADMIN_EMAIL || "gyuui3030@gmail.com").trim().toLowerCase();
const adminPassword = process.env.ADMIN_PASSWORD;
if (adminPassword) {
  let admin = data.users.find(u => u.email.toLowerCase() === adminEmail);
  const credentials = hashPassword(adminPassword);
  if (!admin) {
    admin = { id: crypto.randomUUID(), fullName: "ผู้ดูแลระบบ", email: adminEmail, isAdmin: true };
    data.users.push(admin);
  }
  admin.isAdmin = true;
  admin.passwordSalt = credentials.salt;
  admin.passwordHash = credentials.hash;
  saveData();
}

const sessions = new Map();
function newSession(userId) {
  const token = crypto.randomBytes(32).toString("hex");
  sessions.set(token, { userId, expires: Date.now() + 30 * 24 * 60 * 60 * 1000 });
  return token;
}

function cookies(req) {
  return Object.fromEntries((req.headers.cookie || "").split(";").filter(Boolean).map(part => {
    const i = part.indexOf("="); return [part.slice(0, i).trim(), decodeURIComponent(part.slice(i + 1))];
  }));
}

function currentUser(req) {
  const token = cookies(req)["nextstep_session"];
  const session = token && sessions.get(token);
  if (!session || session.expires < Date.now()) return null;
  return data.users.find(u => u.id === session.userId) || null;
}

function json(res, status, value) {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(value));
}

async function body(req) {
  let text = "";
  for await (const chunk of req) {
    text += chunk;
    if (text.length > 10_000_000) throw new Error("Payload too large");
  }
  return text ? JSON.parse(text) : {};
}

function publicUser(user) {
  return { authenticated: true, id: user.id, name: user.fullName, fullName: user.fullName, email: user.email, isAdmin: !!user.isAdmin };
}

const mime = { ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".svg": "image/svg+xml" };

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
  const p = decodeURIComponent(url.pathname);

  try {
    if (p.startsWith("/api/")) {
      if (p === "/api/health") return json(res, 200, { ok: true });
      if (p === "/api/auth/register" && req.method === "POST") {
        const input = await body(req);
        const email = String(input.email || "").trim().toLowerCase();
        if (!email || !String(input.password || "").trim()) return json(res, 400, { error: "กรุณากรอกอีเมลและรหัสผ่าน" });
        if (String(input.password).length < 12) return json(res, 400, { error: "รหัสผ่านต้องมีอย่างน้อย 12 ตัวอักษร" });
        if (email === adminEmail) return json(res, 403, { error: "ไม่อนุญาตให้ลงทะเบียนบัญชีผู้ดูแลผ่านหน้านี้" });
        if (data.users.some(u => u.email.toLowerCase() === email)) return json(res, 409, { error: "อีเมลนี้ถูกใช้งานแล้ว" });
        const credentials = hashPassword(String(input.password));
        const user = { id: crypto.randomUUID(), fullName: String(input.name || "").trim(), email, passwordSalt: credentials.salt, passwordHash: credentials.hash, isAdmin: false };
        data.users.push(user);
        data.profiles[user.id] = { fullName: user.fullName, nickname: String(input.nickname || ""), phone: String(input.phone || ""), avatar: "", documents: [] };
        saveData();
        const token = newSession(user.id);
        res.setHeader("Set-Cookie", `nextstep_session=${token}; Path=/; HttpOnly; SameSite=Lax${process.env.NODE_ENV === "production" ? "; Secure" : ""}`);
        return json(res, 200, publicUser(user));
      }
      if (p === "/api/auth/login" && req.method === "POST") {
        const input = await body(req);
        const email = String(input.email || "").trim().toLowerCase();
        const user = data.users.find(u => u.email.toLowerCase() === email);
        const accountType = input.accountType || "user";
        if (!user || !verifyPassword(String(input.password || ""), user) || ((accountType === "admin") !== !!user.isAdmin)) {
          return json(res, 401, { error: "อีเมลหรือรหัสผ่านไม่ถูกต้อง หรือไม่มีสิทธิ์เข้าถึงหน้านี้" });
        }
        const token = newSession(user.id);
        res.setHeader("Set-Cookie", `nextstep_session=${token}; Path=/; HttpOnly; SameSite=Lax${process.env.NODE_ENV === "production" ? "; Secure" : ""}`);
        return json(res, 200, publicUser(user));
      }
      if (p === "/api/auth/session" && req.method === "GET") {
        const user = currentUser(req);
        return json(res, 200, user ? publicUser(user) : { authenticated: false, isAdmin: false });
      }
      if (p === "/api/auth/logout" && req.method === "POST") {
        const token = cookies(req)["nextstep_session"]; if (token) sessions.delete(token);
        res.setHeader("Set-Cookie", "nextstep_session=; Path=/; HttpOnly; Max-Age=0; SameSite=Lax");
        return json(res, 200, { ok: true });
      }

      const user = currentUser(req);
      if (!user) return json(res, 401, { error: "กรุณาเข้าสู่ระบบ" });
      if (p === "/api/profile" && req.method === "GET") {
        return json(res, 200, data.profiles[user.id] || { fullName: user.fullName, nickname: "", phone: "", avatar: "", documents: [] });
      }
      if (p === "/api/profile" && req.method === "PUT") {
        const input = await body(req);
        data.profiles[user.id] = { ...(data.profiles[user.id] || {}), fullName: String(input.fullName || user.fullName), nickname: String(input.nickname || ""), phone: String(input.phone || ""), avatar: String(input.avatar || "") };
        saveData(); return json(res, 200, data.profiles[user.id]);
      }
      if (p === "/api/job-records" && ["GET", "POST"].includes(req.method)) return json(res, 200, req.method === "GET" ? [] : { ok: true });
      if (p.startsWith("/api/admin/")) {
        if (!user.isAdmin) return json(res, 403, { error: "ไม่มีสิทธิ์ผู้ดูแลระบบ" });
        if (p === "/api/admin/jobs") return json(res, 200, []);
        if (p === "/api/admin/job-records") return json(res, 200, []);
        if (p === "/api/admin/contact-submissions") return json(res, 200, []);
        if (p === "/api/admin/profiles") return json(res, 200, data.users.filter(u => !u.isAdmin).map(u => ({ userId: u.id, fullName: u.fullName, email: u.email })));
      }
      return json(res, 404, { error: "API ไม่พบ" });
    }

    let file = p === "/" ? "index.html" : p.replace(/^\/+/, "");
    file = path.normalize(file);
    if (file.includes("..")) return json(res, 400, { error: "Invalid path" });
    const full = path.join(root, file);
    if (!fs.existsSync(full) || !fs.statSync(full).isFile()) {
      res.writeHead(404); return res.end("Not found");
    }
    res.writeHead(200, { "Content-Type": mime[path.extname(full).toLowerCase()] || "application/octet-stream" });
    fs.createReadStream(full).pipe(res);
  } catch (error) {
    json(res, error instanceof SyntaxError ? 400 : 500, { error: error.message || "เกิดข้อผิดพลาด" });
  }
});

server.listen(port, () => console.log(`NEXTSTEP listening on ${port}`));
