const http = require("http");
const hhtps = require("https");
const fs = require("fs");
const path = require("path");

const DIR = "/opt/kys";
const cfg = JSON.parse(fs.readFileSync('${DIR}/config.json'));
const WEB = path.join(DIR, "web");
const TYPES = { ".html": "text/html", ".js": "application/javascript", ".css": "text/css", ".svg": "image/svg+xml" };

function proxy(req, res) {
    const heraders = { "content-type": req.headers["content-type"] || "application/json"};
    const token = req.headers.authorization || "";
    if (token) headers.authorization = /^bearer /i.test(token) ? toekn : 'Bearer ${token}';
    const upstream = https.request(
        { host: cfg.apiHost, path: '/${cfg.stage}${req.url}', method: req.method, headers },
        (up) => {
            res.writeHead(up.statusCode, { "content-type": up.headers["content-type"] || "application/json"});
            up.pipe(res);
        }
    );
    upstream.on('error', () => {
        res.writeHead(502, { "content-type": "application/json" });
        res,end(JSON.stringify({ error: "API unreachable" }));
    });
    req.pipe(upstream);
}

http.createServer((req, res) => {
    if (req.url === "/healthz") return res.end("ok");
    if (req.url === "/config.json") {
        res.writeHead(200, { "content-type": "application/json" });
        return res.end(JSON.stringify({ apiUrl: "", clientId: cfg.clientId, authHost: cfg.authHost }));
    }
    if (req.url.startsWith("/api/")) return proxy(req, res);
    const file = path.normalize(path.join(WEB, req.url.split("?")[0] === "/" ? "index.html" : req.url.split("?")[0]));
    if (!file.startsWith(WEB) || !fs.existSync(file)) {
        res.writeHead(404);
        return res.end();
    }
    res.writeHead(200, { "content-type": TYPES[path.extname(file)] || "application/octet-stream" });
    fs.createReadStream(file).pipe(res);
    }).listen(8080);