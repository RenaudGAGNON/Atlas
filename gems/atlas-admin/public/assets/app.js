(() => {
  const token = localStorage.getItem("atlas_operator_token") || "";
  const headers = () => {
    const h = { "content-type": "application/json", accept: "application/json" };
    if (token) h.Authorization = `Bearer ${token}`;
    return h;
  };

  async function api(path, opts = {}) {
    const res = await fetch(path, { ...opts, headers: { ...headers(), ...(opts.headers || {}) } });
    const text = await res.text();
    let data;
    try { data = JSON.parse(text); } catch { data = { raw: text }; }
    if (!res.ok) throw new Error(data.error || res.statusText);
    return data;
  }

  function route() {
    const hash = location.hash.replace(/^#\/?/, "") || "dashboard";
    return hash.split("?")[0].replace(/^\/+/, "");
  }

  function normalizeMenuPath(path, id) {
    if (!path) return `#/${id}`;
    if (path === "/app" || path === "/app/" || path === "#" || path === "#/") return "#/dashboard";
    const hashIdx = path.indexOf("#");
    if (hashIdx >= 0) {
      const hash = path.slice(hashIdx);
      if (hash === "#" || hash === "#/") return "#/dashboard";
      return hash.startsWith("#/") ? hash : `#/${hash.replace(/^#/, "")}`;
    }
    if (path.startsWith("/app/")) return `#/${path.slice(5)}`;
    if (path.startsWith("#/")) return path;
    return `#/${id}`;
  }

  async function renderNav() {
    const nav = document.getElementById("nav");
    let menu = [];
    let groups = [
      { id: "ops", label: "Ops" },
      { id: "org", label: "Org" },
      { id: "improve", label: "Improve" },
      { id: "plugins", label: "Plugins" }
    ];
    try {
      const data = await api("/v1/menu");
      menu = (data.menu || []).map(m => ({
        id: m.id,
        label: m.label,
        path: normalizeMenuPath(m.path, m.id),
        group: m.group || "ops"
      }));
      if (data.groups?.length) groups = data.groups;
    } catch (_) {
      menu = [
        { id: "dashboard", label: "Dashboard", path: "#/dashboard", group: "ops" },
        { id: "chat", label: "Chat", path: "#/chat", group: "ops" },
        { id: "governance", label: "Governance", path: "#/governance", group: "ops" },
        { id: "llm", label: "LLM", path: "#/llm", group: "ops" },
        { id: "privacy", label: "Privacy", path: "#/privacy", group: "ops" },
        { id: "settings", label: "Settings", path: "#/settings", group: "ops" },
        { id: "plugins", label: "Plugins", path: "#/plugins", group: "plugins" }
      ];
    }

    const current = route();
    let html = `<h1>ATLAS</h1>`;
    groups.forEach(g => {
      const items = menu.filter(m => m.group === g.id);
      if (!items.length) return;
      html += `<div class="nav-group">${g.label}</div>`;
      html += items.map(m => {
        const active = current === m.id || current.startsWith(m.id + "/") || (m.id === "plugins" && current.startsWith("plugin/"));
        return `<a data-route="${m.path}" class="${active ? "active" : ""}" href="${m.path}">${m.label}</a>`;
      }).join("");
    });
    nav.innerHTML = html;

    nav.querySelectorAll("a[data-route]").forEach(a => {
      a.addEventListener("click", (e) => {
        e.preventDefault();
        const next = a.getAttribute("data-route");
        if (location.hash === next) render();
        else location.hash = next;
      });
    });
  }

  async function dashboard() {
    const [health, missions, approvals, boot, cron] = await Promise.all([
      api("/v1/health"),
      api("/v1/missions"),
      api("/v1/approvals").catch(() => ({ approvals: [] })),
      api("/v1/system/boot").catch(() => ({ plugins: [] })),
      api("/v1/cron").catch(() => ({ runs: [] }))
    ]);
    return `
      <h2>Dashboard</h2>
      <div class="cards">
        <div class="card"><div class="label">Status</div><div class="value">${health.status}</div></div>
        <div class="card"><div class="label">Missions</div><div class="value">${missions.missions?.length || 0}</div></div>
        <div class="card"><div class="label">Approvals</div><div class="value">${approvals.approvals?.length || 0}</div></div>
        <div class="card"><div class="label">Plugins</div><div class="value">${boot.plugins?.length || 0}</div></div>
        <div class="card"><div class="label">Cron runs</div><div class="value">${cron.runs?.length || 0}</div></div>
      </div>`;
  }

  async function executions() {
    const sessions = await api("/v1/sessions").catch(() => ({ sessions: [] }));
    const rows = (sessions.sessions || []).map(s =>
      `<tr><td><a href="#/executions/${s.id}">${s.id}</a></td><td>${s.last_at || ""}</td></tr>`
    ).join("") || `<tr><td colspan="2" class="muted">No sessions yet</td></tr>`;
    return `<h2>Executions</h2>
      <table><thead><tr><th>Session</th><th>Last activity</th></tr></thead><tbody>${rows}</tbody></table>`;
  }

  async function executionDetail(id) {
    const sourceFilter = new URLSearchParams(location.hash.split("?")[1] || "").get("source") || "";
    const [trace, metrics, log] = await Promise.all([
      api(`/v1/sessions/${id}/trace`).catch(e => ({ error: e.message, spans: [] })),
      api(`/v1/sessions/${id}/metrics`).catch(() => ({})),
      api(`/v1/sessions/${id}/log${sourceFilter ? `?source=${encodeURIComponent(sourceFilter)}` : ""}`).catch(() => ({ records: [] }))
    ]);
    const spans = (trace.spans || []).map(s =>
      `<tr><td>${s.kind}</td><td>${s.duration_ms ?? ""}</td><td>${s.model || ""}</td><td>${s.at || ""}</td></tr>`
    ).join("");
    const records = (log.records || []).map(r => {
      const preview = JSON.stringify(r.payload || {}).slice(0, 160);
      const mode = r.source === "security" && r.payload?.mode
        ? ` ${isolationBadge(r.payload)}`
        : "";
      return `<tr><td>${r.seq ?? ""}</td><td>${r.source || ""}${mode}</td><td><code>${escapeHtml(preview)}</code></td><td>${r.time || r.occurred_at || ""}</td></tr>`;
    }).join("") || `<tr><td colspan="4" class="muted">No session log records</td></tr>`;
    setTimeout(() => {
      const btn = document.getElementById("live-btn");
      if (!btn) return;
      btn.onclick = () => {
        const es = new EventSource(`/v1/sessions/${id}/events/stream`);
        document.getElementById("live-status").textContent = "streaming…";
        es.onmessage = (ev) => {
          document.getElementById("live-status").textContent = `event ${ev.lastEventId || ""}`;
        };
      };
      const filter = document.getElementById("log-source-filter");
      if (filter) {
        filter.value = sourceFilter;
        filter.onchange = () => {
          const src = filter.value.trim();
          location.hash = src ? `executions/${id}?source=${encodeURIComponent(src)}` : `executions/${id}`;
          render();
        };
      }
    }, 0);
    return `<h2>Session ${id}</h2>
      <p class="muted">tokens≈${metrics.llm_tokens_est ?? "—"} · turns=${metrics.turn_count ?? "—"} · deny=${metrics.tool_deny_rate ?? "—"}</p>
      <p><button id="live-btn">Live SSE</button> <span id="live-status" class="muted"></span></p>
      <h3>Trajectory</h3>
      <p><label>Source filter <input id="log-source-filter" placeholder="security / tool: / skill: / system_prompt" /></label></p>
      <table><thead><tr><th>seq</th><th>source</th><th>payload</th><th>at</th></tr></thead><tbody>${records}</tbody></table>
      <h3>Spans</h3>
      <table><thead><tr><th>kind</th><th>ms</th><th>model</th><th>at</th></tr></thead><tbody>${spans}</tbody></table>`;
  }

  async function missions() {
    const data = await api("/v1/missions");
    const rows = (data.missions || []).map(m =>
      `<tr><td>${m.id}</td><td>${m.status}</td><td>${m.objective || ""}</td>
       <td><a href="/missions/${m.id}/view" target="_blank">view</a>
       <button data-run="${m.id}">Run</button></td></tr>`
    ).join("") || `<tr><td colspan="4" class="muted">No missions</td></tr>`;
    setTimeout(() => {
      document.querySelectorAll("[data-run]").forEach(btn => {
        btn.onclick = async () => {
          await api(`/v1/missions/${btn.dataset.run}/run`, { method: "POST", body: "{}" });
          render();
        };
      });
    }, 0);
    return `<h2>Missions</h2>
      <table><thead><tr><th>ID</th><th>Status</th><th>Objective</th><th></th></tr></thead><tbody>${rows}</tbody></table>`;
  }

  async function approvals() {
    const data = await api("/v1/approvals");
    const rows = (data.approvals || []).map(a => {
      const detail = a.params
        ? escapeHtml(typeof a.params === "string" ? a.params : JSON.stringify(a.params))
        : "";
      const label = a.tool
        ? `${escapeHtml(a.tool)}${detail ? `: ${detail}` : ""}`
        : escapeHtml(a.action || "");
      return `<tr>
        <td><code>${escapeHtml(a.id)}</code></td>
        <td>${label}</td>
        <td class="muted">${escapeHtml(a.expires_at || "")}</td>
        <td><button data-approve="${a.id}">Approve</button>
            <button class="secondary" data-deny="${a.id}">Deny</button></td>
      </tr>`;
    }).join("") || `<tr><td colspan="4" class="muted">None pending</td></tr>`;
    setTimeout(() => {
      document.querySelectorAll("[data-approve]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/approvals/${btn.dataset.approve}/resolve`, { method: "POST", body: JSON.stringify({ approved: true }) });
        render();
      });
      document.querySelectorAll("[data-deny]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/approvals/${btn.dataset.deny}/resolve`, { method: "POST", body: JSON.stringify({ approved: false }) });
        render();
      });
    }, 0);
    return `<h2>Approvals</h2>
      <p class="muted">Shell / risky tools create a request here. Approve, then ask the agent to retry.</p>
      <table><thead><tr><th>ID</th><th>Action</th><th>Expires</th><th></th></tr></thead><tbody>${rows}</tbody></table>`;
  }

  async function llmPage() {
    const data = await api("/v1/llm");
    const providers = Object.entries(data.config?.providers || {}).map(([id, p]) => ({ id, ...p }));
    const models = Object.entries(data.config?.models || {}).map(([id, m]) => ({ id, ...m }));

    const providerRow = (p, idx) => `
      <tr data-prov-idx="${idx}">
        <td><input class="llm-id" value="${escapeHtml(p.id || "")}" placeholder="openrouter" /></td>
        <td><input class="llm-label" value="${escapeHtml(p.label || "")}" placeholder="OpenRouter" /></td>
        <td><input class="llm-base-url" value="${escapeHtml(p.base_url || "")}" placeholder="https://…/v1" style="min-width:220px" /></td>
        <td><input class="llm-api-key-env" value="${escapeHtml(p.api_key_env || "")}" placeholder="OPENROUTER_API_KEY" /></td>
        <td><input class="llm-api-key" type="password" value="${escapeHtml(p.api_key || "")}" placeholder="(inline key)" autocomplete="off" /></td>
        <td>${p.api_key_configured === false ? '<span class="warn">key missing</span>' : '<span class="ok">ok</span>'}</td>
        <td><button type="button" class="secondary llm-remove-prov">×</button></td>
      </tr>`;

    const modelRow = (m, idx, providerIds) => {
      const opts = providerIds.map(pid =>
        `<option value="${escapeHtml(pid)}" ${m.provider === pid ? "selected" : ""}>${escapeHtml(pid)}</option>`
      ).join("");
      return `
      <tr data-model-idx="${idx}">
        <td><input class="llm-id" value="${escapeHtml(m.id || "")}" placeholder="auto" /></td>
        <td><input class="llm-label" value="${escapeHtml(m.label || "")}" placeholder="Display name" /></td>
        <td><select class="llm-provider">${opts}</select></td>
        <td><input class="llm-model" value="${escapeHtml(m.model || "")}" placeholder="openrouter/auto" style="min-width:180px" /></td>
        <td><input class="llm-desc" value="${escapeHtml(m.description || "")}" placeholder="optional" style="min-width:160px" /></td>
        <td><button type="button" class="secondary llm-remove-model">×</button></td>
      </tr>`;
    };

    const providerIds = providers.map(p => p.id).filter(Boolean);
    const html = `
      <h2>LLM</h2>
      <div class="llm-help">
        <p><strong>Provider</strong> = connexion (URL + clé API). <strong>Modèle</strong> = preset référençable par les agents (<code>model: auto</code>).</p>
        <p><code>openrouter/auto</code> n'est pas un modèle OpenAI : c'est le <em>routeur</em> d'OpenRouter qui choisit automatiquement le modèle selon la requête. Pour un modèle fixe, mets par ex. <code>anthropic/claude-sonnet-4</code>.</p>
      </div>

      <h3>Providers</h3>
      <p class="muted">Base URL complète incluant <code>/v1</code>. Clé via variable d'env (recommandé) ou inline.</p>
      <table class="llm-table" id="llm-providers">
        <thead><tr>
          <th>ID</th><th>Label</th><th>Base URL</th><th>API key env</th><th>API key inline</th><th>Status</th><th></th>
        </tr></thead>
        <tbody>${providers.map(providerRow).join("") || `<tr><td colspan="7" class="muted">Aucun provider</td></tr>`}</tbody>
      </table>
      <button type="button" id="llm-add-prov" class="secondary">+ Provider</button>

      <h3 style="margin-top:1.5rem">Modèles</h3>
      <p class="muted">Presets utilisés par les agents et le chat. Défaut router : <code>${escapeHtml(data.default_model || "auto")}</code></p>
      <table class="llm-table" id="llm-models">
        <thead><tr>
          <th>ID</th><th>Label</th><th>Provider</th><th>Model ID</th><th>Description</th><th></th>
        </tr></thead>
        <tbody>${models.map((m, i) => modelRow(m, i, providerIds)).join("") || `<tr><td colspan="6" class="muted">Aucun modèle</td></tr>`}</tbody>
      </table>
      <button type="button" id="llm-add-model" class="secondary">+ Modèle</button>

      <div class="row" style="margin-top:1rem">
        <button type="button" id="llm-save">Enregistrer</button>
        <span id="llm-status" class="muted"></span>
      </div>`;

    setTimeout(() => {
      const provBody = document.querySelector("#llm-providers tbody");
      const modelBody = document.querySelector("#llm-models tbody");
      const status = document.getElementById("llm-status");

      const currentProviderIds = () =>
        [...provBody.querySelectorAll("tr")].map(tr => tr.querySelector(".llm-id")?.value.trim()).filter(Boolean);

      const refreshModelProviderSelects = () => {
        const ids = currentProviderIds();
        modelBody.querySelectorAll("tr").forEach(tr => {
          const sel = tr.querySelector(".llm-provider");
          if (!sel) return;
          const cur = sel.value;
          sel.innerHTML = ids.map(id => `<option value="${escapeHtml(id)}">${escapeHtml(id)}</option>`).join("");
          if (ids.includes(cur)) sel.value = cur;
          else if (ids.length) sel.value = ids[0];
        });
      };

      const collectProviders = () => {
        const out = {};
        provBody.querySelectorAll("tr").forEach(tr => {
          const id = tr.querySelector(".llm-id")?.value.trim();
          if (!id) return;
          const row = {
            label: tr.querySelector(".llm-label")?.value.trim() || id,
            base_url: tr.querySelector(".llm-base-url")?.value.trim()
          };
          const env = tr.querySelector(".llm-api-key-env")?.value.trim();
          const key = tr.querySelector(".llm-api-key")?.value.trim();
          if (env) row.api_key_env = env;
          if (key) row.api_key = key;
          out[id] = row;
        });
        return out;
      };

      const collectModels = () => {
        const out = {};
        modelBody.querySelectorAll("tr").forEach(tr => {
          const id = tr.querySelector(".llm-id")?.value.trim();
          if (!id) return;
          const row = {
            label: tr.querySelector(".llm-label")?.value.trim() || id,
            provider: tr.querySelector(".llm-provider")?.value,
            model: tr.querySelector(".llm-model")?.value.trim()
          };
          const desc = tr.querySelector(".llm-desc")?.value.trim();
          if (desc) row.description = desc;
          out[id] = row;
        });
        return out;
      };

      document.getElementById("llm-add-prov").onclick = () => {
        const idx = provBody.querySelectorAll("tr").length;
        provBody.insertAdjacentHTML("beforeend", providerRow({ id: "", label: "", base_url: "" }, idx));
        provBody.querySelector(`tr[data-prov-idx="${idx}"] .llm-remove-prov`).onclick = (e) => {
          e.target.closest("tr").remove();
          refreshModelProviderSelects();
        };
        refreshModelProviderSelects();
      };

      document.getElementById("llm-add-model").onclick = () => {
        const ids = currentProviderIds();
        const idx = modelBody.querySelectorAll("tr").length;
        modelBody.insertAdjacentHTML("beforeend", modelRow({ id: "", label: "", provider: ids[0], model: "" }, idx, ids));
        modelBody.querySelector(`tr[data-model-idx="${idx}"] .llm-remove-model`).onclick = (e) => {
          e.target.closest("tr").remove();
        };
      };

      provBody.querySelectorAll(".llm-remove-prov").forEach(btn => {
        btn.onclick = () => { btn.closest("tr").remove(); refreshModelProviderSelects(); };
      });
      modelBody.querySelectorAll(".llm-remove-model").forEach(btn => {
        btn.onclick = () => btn.closest("tr").remove();
      });

      document.getElementById("llm-save").onclick = async () => {
        status.textContent = "Saving…";
        try {
          await api("/v1/llm", {
            method: "PUT",
            body: JSON.stringify({
              config: { providers: collectProviders(), models: collectModels() }
            })
          });
          status.textContent = "Saved.";
          setTimeout(() => render(), 400);
        } catch (e) {
          status.textContent = e.message;
        }
      };
    }, 0);

    return html;
  }

  async function governance() {
    const main = document.createElement("div");
    const approvalsData = await api("/v1/approvals").catch(() => ({ approvals: [] }));
    const rows = (approvalsData.approvals || []).map(a =>
      `<tr><td>${a.id}</td><td>${a.action}</td>
       <td><button data-approve="${a.id}">Approve</button>
           <button class="secondary" data-deny="${a.id}">Deny</button></td></tr>`
    ).join("") || `<tr><td colspan="3" class="muted">None pending</td></tr>`;
    const approvalsHtml = `<table><thead><tr><th>ID</th><th>Action</th><th></th></tr></thead><tbody>${rows}</tbody></table>`;

    try {
      const schema = await api("/v1/ui/schemas/governance");
      await window.AtlasSchemaForm.mount(main, schema, {
        loadConfig: (name) => api(`/v1/config/${name}`),
        saveConfig: async (name, data) => {
          await api(`/v1/config/${name}`, { method: "PUT", body: JSON.stringify({ data }) });
          await api("/v1/system/reload", { method: "POST", body: JSON.stringify({ kind: "config" }) });
        },
        approvalsHtml
      });
      setTimeout(() => {
        main.querySelectorAll("[data-approve]").forEach(btn => btn.onclick = async () => {
          await api(`/v1/approvals/${btn.dataset.approve}/resolve`, { method: "POST", body: JSON.stringify({ approved: true }) });
          render();
        });
        main.querySelectorAll("[data-deny]").forEach(btn => btn.onclick = async () => {
          await api(`/v1/approvals/${btn.dataset.deny}/resolve`, { method: "POST", body: JSON.stringify({ approved: false }) });
          render();
        });
      }, 0);
      return main.innerHTML;
    } catch (e) {
      return `<h2>Governance</h2><p class="error">${e.message}</p>${approvalsHtml}`;
    }
  }

  async function privacyPage() {
    const data = await api("/v1/privacy");
    const rules = data.rules || [];
    const profile = data.profile || {};
    const rows = rules.map((r, i) => `
      <tr data-idx="${i}">
        <td><input type="checkbox" data-f="enabled" ${r.enabled !== false ? "checked" : ""}/></td>
        <td><input data-f="id" value="${esc(r.id || "")}" style="min-width:7rem"/></td>
        <td>
          <select data-f="category">
            ${["pii","secret","system","custom"].map(c =>
              `<option value="${c}" ${r.category === c ? "selected" : ""}>${c}</option>`
            ).join("")}
          </select>
        </td>
        <td><input data-f="label" value="${esc(r.label || "")}" style="min-width:10rem"/></td>
        <td><input data-f="pattern" value="${esc(r.pattern || "")}" style="min-width:16rem;font-family:var(--font-mono)"/></td>
        <td><input data-f="flags" value="${esc(r.flags || "")}" style="width:3rem"/></td>
        <td><button class="secondary" data-del="${i}" type="button">×</button></td>
      </tr>`).join("") || `<tr><td colspan="7" class="muted">No rules</td></tr>`;

    setTimeout(() => {
      const root = document.getElementById("privacy-root");
      if (!root) return;

      root.querySelector("#privacy-add").onclick = () => {
        const tbody = root.querySelector("tbody");
        const i = tbody.querySelectorAll("tr[data-idx]").length;
        const tr = document.createElement("tr");
        tr.dataset.idx = String(i);
        tr.innerHTML = `
          <td><input type="checkbox" data-f="enabled" checked/></td>
          <td><input data-f="id" value="custom_${i}"/></td>
          <td><select data-f="category"><option>pii</option><option>secret</option><option>system</option><option selected>custom</option></select></td>
          <td><input data-f="label" value="Custom rule"/></td>
          <td><input data-f="pattern" placeholder="regex"/></td>
          <td><input data-f="flags" value="i" style="width:3rem"/></td>
          <td><button class="secondary" data-del="${i}" type="button">×</button></td>`;
        tbody.appendChild(tr);
        wireDelete(root);
      };

      root.querySelector("#privacy-save").onclick = async () => {
        const payload = collectPrivacy(root);
        await api("/v1/privacy", { method: "PUT", body: JSON.stringify(payload) });
        await api("/v1/system/reload", { method: "POST", body: JSON.stringify({ kind: "privacy" }) });
        render();
      };

      root.querySelector("#privacy-preview").onclick = async () => {
        const text = root.querySelector("#privacy-sample").value;
        const out = await api("/v1/privacy/preview", { method: "POST", body: JSON.stringify({ text }) });
        root.querySelector("#privacy-preview-out").textContent = out.redacted || "";
      };

      wireDelete(root);
    }, 0);

    const sampleName = [profile.first_name, profile.last_name].filter(Boolean).join(" ") || "Alice Dupont";
    return `<div id="privacy-root">
      <h2>Privacy</h2>
      <p class="muted">Rules applied on <code>pre_llm_call</code> before messages reach the LLM. Seed: <code>config/privacy.yml</code>.</p>
      <div class="row" style="gap:1rem;align-items:center;margin-bottom:1rem;flex-wrap:wrap">
        <label><input type="checkbox" id="privacy-enabled" ${data.enabled !== false ? "checked" : ""}/> Enabled</label>
        <label>Store
          <select id="privacy-store">
            <option value="file" ${data.store === "file" ? "selected" : ""}>Local file</option>
            <option value="db" ${data.store === "db" ? "selected" : ""}>Database</option>
          </select>
        </label>
        <label style="flex:1;min-width:12rem">Replacement
          <input id="privacy-replacement" value="${esc(data.default_replacement || "[REDACTED:{id}]")}"/>
        </label>
        <button id="privacy-save" type="button">Save</button>
        <button class="secondary" id="privacy-add" type="button">Add rule</button>
      </div>
      <p class="muted">Active backend: <code>${esc(data.backend || data.store || "file")}</code> · ${esc(data.file_path || "")}</p>

      <h3>Personal profile</h3>
      <p class="muted">First/last name (and aliases) are redacted as whole words even without labels. Prefer <strong>Database</strong> store so they are not committed to git.</p>
      <div class="row" style="gap:1rem;flex-wrap:wrap;margin-bottom:1rem">
        <label>First name
          <input id="privacy-first-name" value="${esc(profile.first_name || "")}" placeholder="Renaud"/>
        </label>
        <label>Last name
          <input id="privacy-last-name" value="${esc(profile.last_name || "")}" placeholder="…"/>
        </label>
        <label style="flex:1;min-width:14rem">Aliases (comma-separated)
          <input id="privacy-aliases" value="${esc((profile.aliases || []).join(", "))}" placeholder="nickname, maiden name"/>
        </label>
      </div>

      <table>
        <thead><tr><th>On</th><th>Id</th><th>Category</th><th>Label</th><th>Pattern</th><th>Flags</th><th></th></tr></thead>
        <tbody>${rows}</tbody>
      </table>
      <h3>Preview</h3>
      <textarea id="privacy-sample" rows="3" placeholder="Paste sample text with PII / secrets…">Bonjour ${esc(sampleName)}, contact jane.doe@example.com — IBAN FR7630006000011234567890189</textarea>
      <div class="row" style="margin-top:.5rem"><button class="secondary" id="privacy-preview" type="button">Test redaction</button></div>
      <pre id="privacy-preview-out" class="muted" style="margin-top:.75rem;white-space:pre-wrap"></pre>
    </div>`;

    function esc(s) {
      return String(s ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
    }

    function wireDelete(root) {
      root.querySelectorAll("[data-del]").forEach(btn => {
        btn.onclick = () => btn.closest("tr")?.remove();
      });
    }

    function collectPrivacy(root) {
      const rules = [...root.querySelectorAll("tbody tr[data-idx]")].map(tr => ({
        enabled: !!tr.querySelector('[data-f="enabled"]')?.checked,
        id: tr.querySelector('[data-f="id"]')?.value?.trim(),
        category: tr.querySelector('[data-f="category"]')?.value,
        label: tr.querySelector('[data-f="label"]')?.value,
        pattern: tr.querySelector('[data-f="pattern"]')?.value,
        flags: tr.querySelector('[data-f="flags"]')?.value || ""
      })).filter(r => r.id && r.pattern);
      const aliases = (root.querySelector("#privacy-aliases")?.value || "")
        .split(",")
        .map(s => s.trim())
        .filter(Boolean);
      return {
        enabled: !!root.querySelector("#privacy-enabled")?.checked,
        store: root.querySelector("#privacy-store")?.value || "file",
        default_replacement: root.querySelector("#privacy-replacement")?.value || "[REDACTED:{id}]",
        profile: {
          first_name: root.querySelector("#privacy-first-name")?.value?.trim() || "",
          last_name: root.querySelector("#privacy-last-name")?.value?.trim() || "",
          aliases
        },
        rules
      };
    }
  }

  function isolationBadge(iso) {
    const mode = isolationMode(iso);
    if (!mode) return "";
    const unavailable = isolationField(iso, "available") === false ? " unavailable" : "";
    return `<span class="isolation-badge isolation-${escapeHtml(mode)}${unavailable}" title="${escapeHtml(isolationTitle(iso))}">${escapeHtml(mode)}</span>`;
  }

  function isolationField(iso, key) {
    if (!iso || typeof iso === "string") return undefined;
    return iso[key] ?? iso[key.replace(/([A-Z])/g, "_$1").toLowerCase()];
  }

  function isolationMode(iso) {
    if (!iso) return "";
    if (typeof iso === "string") return iso;
    return isolationField(iso, "mode") || "";
  }

  function isolationTitle(iso) {
    if (!iso || typeof iso === "string") return iso || "";
    const parts = [
      `mode=${isolationField(iso, "mode") || "?"}`,
      isolationField(iso, "isolation") ? `isolation=${isolationField(iso, "isolation")}` : null,
      isolationField(iso, "trust") ? `trust=${isolationField(iso, "trust")}` : null,
      isolationField(iso, "runner") ? `runner=${isolationField(iso, "runner")}` : null,
      isolationField(iso, "available") === false ? "unavailable" : null
    ].filter(Boolean);
    return parts.join(" · ");
  }

  async function agentsPage() {
    const data = await api("/v1/agents");
    const rows = (data.agents || []).map(a =>
      `<tr>
        <td><a href="#/agents/${a.id}">${a.name || a.id}</a></td>
        <td>${a.role || ""}</td>
        <td>${a.team || ""}</td>
        <td>${isolationBadge(a.execution) || "—"}</td>
        <td>${a.memory_scope || ""}</td>
        <td>${(a.bindings || []).map(b => `${b.surface}:${b.channel_id}`).join(", ") || "—"}</td>
        <td>${a.enabled ? "yes" : "no"}</td>
      </tr>`
    ).join("");
    setTimeout(() => {
      const form = document.getElementById("agent-create");
      if (!form) return;
      form.onsubmit = async (e) => {
        e.preventDefault();
        const id = document.getElementById("new-agent-id").value.trim();
        const role = document.getElementById("new-agent-role").value.trim();
        const team = document.getElementById("new-agent-team").value.trim();
        const name = document.getElementById("new-agent-name").value.trim() || id;
        await api("/v1/agents", {
          method: "POST",
          body: JSON.stringify({ id, name, role: role || id, team, soul: `# ${name}\n\nYou are ${name}.\n` })
        });
        location.hash = `#/agents/${id}`;
      };
    }, 0);
    return `<h2>Agents</h2>
      <p class="muted">Each agent has a soul, private memory scope, and channel bindings (Discord today, extensible).</p>
      <table><thead><tr><th>Name</th><th>Role</th><th>Team</th><th>Mode</th><th>Memory</th><th>Bindings</th><th>On</th></tr></thead>
      <tbody>${rows || "<tr><td colspan=7 class=muted>none</td></tr>"}</tbody></table>
      <h3>Create agent</h3>
      <form id="agent-create" class="row" style="flex-wrap:wrap;max-width:720px">
        <input id="new-agent-id" placeholder="id (slug)" required />
        <input id="new-agent-name" placeholder="display name" />
        <input id="new-agent-role" placeholder="role (architect…)" />
        <input id="new-agent-team" placeholder="team (dev…)" />
        <button type="submit">Create</button>
      </form>`;
  }

  async function agentDetail(id) {
    const [data, modelsData] = await Promise.all([
      api(`/v1/agents/${id}`),
      api("/v1/models").catch(() => ({ models: [] }))
    ]);
    const a = data.agent;
    const modelOpts = (modelsData.models || []).map(m =>
      `<option value="${escapeHtml(m.id)}" ${a.model === m.id ? "selected" : ""}>${escapeHtml(m.label || m.id)}${m.provider_label ? ` · ${escapeHtml(m.provider_label)}` : ""}</option>`
    ).join("");
    const bindings = (a.bindings || []).map(b =>
      `<tr><td>${b.surface}</td><td>${b.channel_id}</td>
       <td><button data-unbind="${b.surface}|${b.channel_id}" type="button">Remove</button></td></tr>`
    ).join("");
    setTimeout(() => {
      const save = document.getElementById("agent-save");
      const del = document.getElementById("agent-delete");
      const bind = document.getElementById("agent-bind");
      const memForm = document.getElementById("agent-mem");
      if (save) save.onclick = async () => {
        await api(`/v1/agents/${id}`, {
          method: "PUT",
          body: JSON.stringify({
            name: document.getElementById("agent-name").value.trim(),
            role: document.getElementById("agent-role").value.trim(),
            team: document.getElementById("agent-team").value.trim(),
            description: document.getElementById("agent-desc").value.trim(),
            enabled: document.getElementById("agent-enabled").checked,
            model: document.getElementById("agent-model").value.trim() || null,
            soul: document.getElementById("agent-soul").value
          })
        });
        location.reload();
      };
      if (del) del.onclick = async () => {
        if (!confirm(`Delete agent ${id}?`)) return;
        await api(`/v1/agents/${id}`, { method: "DELETE" });
        location.hash = "#/agents";
      };
      if (bind) bind.onclick = async () => {
        const surface = document.getElementById("bind-surface").value.trim() || "discord";
        const channel_id = document.getElementById("bind-channel").value.trim();
        if (!channel_id) return alert("channel_id required");
        await api(`/v1/agents/${id}/bindings`, {
          method: "POST",
          body: JSON.stringify({ surface, channel_id })
        });
        location.reload();
      };
      document.querySelectorAll("[data-unbind]").forEach(btn => {
        btn.onclick = async () => {
          const [surface, channel_id] = btn.dataset.unbind.split("|");
          await api(`/v1/agents/${id}/bindings`, {
            method: "DELETE",
            body: JSON.stringify({ surface, channel_id })
          });
          location.reload();
        };
      });
      if (memForm) memForm.onsubmit = async (e) => {
        e.preventDefault();
        const q = document.getElementById("agent-mem-q").value.trim();
        const out = document.getElementById("agent-mem-out");
        const res = await api(`/v1/agents/${id}/memory?q=${encodeURIComponent(q)}`);
        out.textContent = JSON.stringify(res, null, 2);
      };
      const retain = document.getElementById("agent-mem-retain");
      if (retain) retain.onclick = async () => {
        const content = document.getElementById("agent-mem-content").value.trim();
        if (!content) return;
        await api(`/v1/agents/${id}/memory`, {
          method: "POST",
          body: JSON.stringify({ content })
        });
        document.getElementById("agent-mem-content").value = "";
        alert("Retained in " + a.memory_scope);
      };
    }, 0);
    const exec = a.execution || {};
    const execLine = exec.mode
      ? `${isolationBadge(exec)} <span class="muted">${escapeHtml(isolationTitle(exec))}</span>`
      : `<span class="muted">—</span>`;
    return `<h2>Agent · ${a.name || a.id}</h2>
      <p class="muted"><a href="#/agents">← Agents</a> · scope <code>${a.memory_scope}</code></p>
      <p>Execution mode ${execLine}</p>
      <div class="row" style="flex-wrap:wrap;gap:8px;max-width:720px">
        <label>Name <input id="agent-name" value="${escapeHtml(a.name || "")}" /></label>
        <label>Role <input id="agent-role" value="${escapeHtml(a.role || "")}" /></label>
        <label>Team <input id="agent-team" value="${escapeHtml(a.team || "")}" /></label>
        <label>Model
          <select id="agent-model">
            <option value="">(router default)</option>
            ${modelOpts}
          </select>
        </label>
        <label><input id="agent-enabled" type="checkbox" ${a.enabled ? "checked" : ""} /> Enabled</label>
      </div>
      <p><label>Description<br/><input id="agent-desc" style="width:100%;max-width:720px" value="${escapeHtml(a.description || "")}" /></label></p>
      <h3>Soul</h3>
      <textarea id="agent-soul" rows="12" style="width:100%;max-width:900px;font-family:ui-monospace,monospace">${escapeHtml(a.soul || "")}</textarea>
      <div class="row" style="margin-top:8px">
        <button id="agent-save" type="button">Save</button>
        <button id="agent-delete" type="button" class="danger">Delete</button>
      </div>
      <h3>Bindings</h3>
      <table><thead><tr><th>Surface</th><th>Channel</th><th></th></tr></thead>
      <tbody>${bindings || "<tr><td colspan=3 class=muted>none</td></tr>"}</tbody></table>
      <div class="row" style="max-width:560px">
        <input id="bind-surface" placeholder="surface (discord|web|…)" value="discord" />
        <input id="bind-channel" placeholder="channel_id" />
        <button id="agent-bind" type="button">Bind</button>
      </div>
      <h3>Memory (${a.memory_scope})</h3>
      <form id="agent-mem" class="row" style="max-width:640px">
        <input id="agent-mem-q" placeholder="Search agent memory…" />
        <button type="submit">Search</button>
      </form>
      <div class="row" style="max-width:640px;margin-top:8px">
        <input id="agent-mem-content" placeholder="Retain a note…" style="flex:1" />
        <button id="agent-mem-retain" type="button">Retain</button>
      </div>
      <pre id="agent-mem-out" class="muted"></pre>`;
  }

  function escapeHtml(s) {
    return String(s || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  async function orgPage() {
    const [teams, roles, services, gateway, swarm, cron] = await Promise.all([
      api("/v1/teams"),
      api("/v1/roles"),
      api("/v1/org/services"),
      api("/v1/gateway").catch(() => ({})),
      api("/v1/swarm").catch(() => ({ agents: [] })),
      api("/v1/cron").catch(() => ({ runs: [], workflow_paths: [] }))
    ]);
    const teamRows = (teams.teams || []).map(t =>
      `<tr><td>${t.id}</td><td>${(t.workflows || []).join(", ")}</td></tr>`
    ).join("");
    const roleRows = (roles.roles || []).map(r =>
      `<tr><td>${r.id}</td><td>${(r.toolset || []).slice(0, 6).join(", ")}</td><td>${r.soul ? "yes" : "no"}</td></tr>`
    ).join("");
    const svc = services.services || [];
    const svcRows = svc.map(s =>
      `<tr><td>${s.id}</td><td>${s.team}</td><td>${s.orchestrator_role || ""}</td><td>${(s.discord_channels || []).join(", ")}</td></tr>`
    ).join("");
    return `<h2>Org</h2>
      ${discordGatewaySection(gateway)}
      <h3>Teams</h3><table><thead><tr><th>ID</th><th>Workflows</th></tr></thead><tbody>${teamRows}</tbody></table>
      <h3>Roles</h3><table><thead><tr><th>ID</th><th>Toolset</th><th>Soul</th></tr></thead><tbody>${roleRows}</tbody></table>
      <h3>Services</h3><table><thead><tr><th>ID</th><th>Team</th><th>Orchestrator</th><th>Channels</th></tr></thead><tbody>${svcRows || "<tr><td colspan=4 class=muted>none</td></tr>"}</tbody></table>
      <h3>Swarm</h3><pre>${JSON.stringify(swarm, null, 2)}</pre>
      <h3>Cron</h3><pre>${JSON.stringify(cron, null, 2)}</pre>`;
  }

  function discordGatewaySection(gateway) {
    if (!gateway || !Object.keys(gateway).length) {
      return `<h3>Discord</h3><p class="muted">Gateway config unavailable.</p>`;
    }
    const tokenOk = gateway.token_configured
      ? '<span class="ok">set</span>'
      : '<span class="warn">missing</span>';
    const appIdOk = gateway.application_id_configured
      ? '<span class="ok">set</span>'
      : '<span class="warn">missing</span>';
    const users = (gateway.allowed_users || []).map(u => `<code>${escapeHtml(u)}</code>`).join(", ")
      || '<span class="muted">none</span>';
    const bindingRows = (gateway.agent_bindings || []).map(b =>
      `<tr>
        <td><a href="#/agents/${escapeHtml(b.agent_id)}">${escapeHtml(b.agent_name || b.agent_id)}</a></td>
        <td>${escapeHtml(b.role || "")}</td>
        <td>${escapeHtml(b.team || "")}</td>
        <td><code>${escapeHtml(b.channel_id)}</code></td>
        <td>${b.enabled === false ? "off" : "on"}</td>
      </tr>`
    ).join("") || `<tr><td colspan="5" class="muted">No Discord agent bindings</td></tr>`;
    const serviceRows = (gateway.service_channels || []).map(s =>
      `<tr>
        <td>${escapeHtml(s.service_id)}</td>
        <td>${escapeHtml(s.team || "")}</td>
        <td>${escapeHtml(s.orchestrator_role || "")}</td>
        <td><code>${escapeHtml(s.channel_id)}</code></td>
      </tr>`
    ).join("") || `<tr><td colspan="4" class="muted">No org service Discord channels</td></tr>`;

    return `<h3>Discord</h3>
      <p class="muted">Effective gateway config from <code>${escapeHtml(gateway.config_path || "config/gateway/discord.yml")}</code>${gateway.config_present === false ? " (file missing)" : ""}.</p>
      <div class="cards">
        <div class="card"><div class="label">Bot token (${escapeHtml(gateway.token_env || "DISCORD_BOT_TOKEN")})</div><div class="value">${tokenOk}</div></div>
        <div class="card"><div class="label">Application ID</div><div class="value">${appIdOk}</div></div>
        <div class="card"><div class="label">Pairing</div><div class="value">${gateway.pairing_enabled === false ? "off" : "on"}</div></div>
        <div class="card"><div class="label">Allowed users</div><div class="value">${gateway.allowed_users_count ?? (gateway.allowed_users || []).length}</div></div>
      </div>
      <table>
        <thead><tr><th>Setting</th><th>Value</th></tr></thead>
        <tbody>
          <tr><td>Pairing code</td><td><code>${escapeHtml(gateway.pairing_code || "—")}</code></td></tr>
          <tr><td>Allowed users</td><td>${users}</td></tr>
          <tr><td>Notify channel</td><td>${gateway.notify_channel ? `<code>${escapeHtml(gateway.notify_channel)}</code>` : '<span class="muted">DISCORD_NOTIFY_CHANNEL unset</span>'}</td></tr>
          <tr><td>Worker script</td><td><code>${escapeHtml(gateway.worker_script || "—")}</code></td></tr>
        </tbody>
      </table>
      <h4>Agent channel bindings</h4>
      <table>
        <thead><tr><th>Agent</th><th>Role</th><th>Team</th><th>Channel ID</th><th>Enabled</th></tr></thead>
        <tbody>${bindingRows}</tbody>
      </table>
      <h4>Org service channels</h4>
      <table>
        <thead><tr><th>Service</th><th>Team</th><th>Orchestrator</th><th>Channel ID</th></tr></thead>
        <tbody>${serviceRows}</tbody>
      </table>`;
  }

  async function memoryPage() {
    setTimeout(() => {
      const form = document.getElementById("mem-search");
      const out = document.getElementById("mem-out");
      if (!form) return;
      form.onsubmit = async (e) => {
        e.preventDefault();
        const q = document.getElementById("mem-q").value.trim();
        const data = await api(`/v1/memory/search?q=${encodeURIComponent(q)}`);
        out.textContent = JSON.stringify(data, null, 2);
      };
      document.getElementById("dec-btn").onclick = async () => {
        const data = await api("/v1/memory/decisions?project_id=agentai");
        out.textContent = JSON.stringify(data, null, 2);
      };
    }, 0);
    return `<h2>Memory</h2>
      <form id="mem-search" class="row" style="max-width:640px">
        <input id="mem-q" placeholder="Search recall…" />
        <button type="submit">Search</button>
        <button type="button" id="dec-btn">Decisions</button>
      </form>
      <p><a href="/graph/agentai/view" target="_blank">Decision graph view</a></p>
      <pre id="mem-out" class="muted"></pre>`;
  }

  async function plugins() {
    const data = await api("/v1/plugins");
    const rows = (data.plugins || []).map(p => {
      const enabled = p.enabled !== false;
      return `<tr>
        <td>${p.name}</td><td>${p.version || ""}</td>
        <td>${enabled ? "on" : "off"}</td>
        <td>${(p.tools || []).join(", ")}</td>
        <td>
          <button data-enable="${p.name}" ${enabled ? "disabled" : ""}>Enable</button>
          <button data-disable="${p.name}" ${enabled ? "" : "disabled"}>Disable</button>
          ${p.admin ? `<a href="#/plugin/${p.name}">admin</a>` : ""}
        </td>
      </tr>`;
    }).join("");
    setTimeout(() => {
      document.querySelectorAll("[data-enable]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/plugins/${btn.dataset.enable}/enable`, { method: "POST", body: "{}" });
        render();
      });
      document.querySelectorAll("[data-disable]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/plugins/${btn.dataset.disable}/disable`, { method: "POST", body: "{}" });
        render();
      });
    }, 0);
    return `<h2>Plugins</h2>
      <p class="muted">Install from path via API <code>POST /v1/plugins/install</code>.</p>
      <table><thead><tr><th>Name</th><th>Version</th><th>Enabled</th><th>Tools</th><th>Actions</th></tr></thead>
      <tbody>${rows || `<tr><td colspan="5" class="muted">No plugins</td></tr>`}</tbody></table>`;
  }

  async function workspacesPage() {
    const data = await api("/v1/workspaces").catch(() => ({ workspaces: [] }));
    const rows = (data.workspaces || []).map(w => {
      const members = (w.members || []).map(m => `${m.user_id}:${m.role}`).join(", ");
      return `<tr>
        <td>${w.id.slice(0, 8)}…</td>
        <td>${w.project_slug}</td>
        <td>${w.session_id?.slice?.(0, 8) || w.session_id}…</td>
        <td>${members}</td>
        <td>
          <button data-handoff="${w.id}">Handoff→bob</button>
          <button data-turn="${w.id}">Take turn</button>
        </td>
      </tr>`;
    }).join("") || `<tr><td colspan="5" class="muted">No workspaces</td></tr>`;
    setTimeout(() => {
      const create = document.getElementById("ws-create");
      if (create) create.onclick = async () => {
        await api("/v1/workspaces", {
          method: "POST",
          body: JSON.stringify({ project_slug: "atlas", team_id: "dev", owner_id: "alice" })
        });
        render();
      };
      document.querySelectorAll("[data-handoff]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/workspaces/${btn.dataset.handoff}/handoff`, {
          method: "POST",
          body: JSON.stringify({ to_user: "bob", from_user: "alice" })
        });
        render();
      });
      document.querySelectorAll("[data-turn]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/workspaces/${btn.dataset.turn}/turn`, {
          method: "POST",
          body: JSON.stringify({ user_id: "alice" })
        });
        render();
      });
    }, 0);
    return `<h2>Shared Workspaces</h2>
      <button id="ws-create">Create workspace</button>
      <table><thead><tr><th>ID</th><th>Project</th><th>Session</th><th>Members</th><th></th></tr></thead>
      <tbody>${rows}</tbody></table>`;
  }

  async function mcpAppsPage() {
    const data = await api("/v1/mcp/apps").catch(() => ({ apps: [] }));
    const cards = (data.apps || []).map(a =>
      `<div class="card" style="margin:1rem 0;padding:1rem">
        <h3>${a.title || a.name}</h3>
        <p class="muted">${a.description || ""}</p>
        ${a.ui_url ? `<iframe src="${a.ui_url}" sandbox="allow-scripts" style="width:100%;height:240px;border:1px solid var(--border);border-radius:8px"></iframe>` : "<p>No UI</p>"}
      </div>`
    ).join("") || `<p class="muted">No MCP Apps</p>`;
    return `<h2>MCP Apps</h2><p class="muted">Sandboxed interactive server UIs (EPIC-64).</p>${cards}`;
  }

  async function pluginPanel(name) {
    const data = await api(`/v1/plugins/${name}/admin`).catch(() => null);
    if (data?.api?.mount) {
      const mountPath = data.api.mount;
      return `<h2>${name}</h2><iframe src="${mountPath}/view" style="width:100%;height:70vh;border:1px solid var(--border);border-radius:8px;background:#fff"></iframe>`;
    }
    return `<h2>${name}</h2><p class="muted">No admin panel registered. Declare admin: in plugin.yaml.</p>`;
  }

  async function improve() {
    const [data, rex] = await Promise.all([
      api("/v1/improve/proposals").catch(() => ({ proposals: [] })),
      api("/v1/rex").catch(() => ({ reports: [] }))
    ]);
    const rows = (data.proposals || []).map(p =>
      `<tr><td>${p.id}</td><td>${p.kind}</td><td>${p.status}</td>
       <td><button data-apply="${p.id}">Apply</button> <button data-reject="${p.id}">Reject</button></td></tr>`
    ).join("") || `<tr><td colspan="4" class="muted">No proposals</td></tr>`;
    setTimeout(() => {
      document.querySelectorAll("[data-apply]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/improve/proposals/${btn.dataset.apply}/apply`, { method: "POST", body: "{}" });
        render();
      });
      document.querySelectorAll("[data-reject]").forEach(btn => btn.onclick = async () => {
        await api(`/v1/improve/proposals/${btn.dataset.reject}/reject`, { method: "POST", body: "{}" });
        render();
      });
      const rexBtn = document.getElementById("rex-run");
      if (rexBtn) rexBtn.onclick = async () => {
        const result = await api("/v1/rex/weekly", { method: "POST", body: JSON.stringify({ dry_run: true }) });
        alert(JSON.stringify(result).slice(0, 400));
        render();
      };
    }, 0);
    return `<h2>Improve / REX</h2>
      <table><thead><tr><th>ID</th><th>Kind</th><th>Status</th><th></th></tr></thead><tbody>${rows}</tbody></table>
      <h3>Weekly REX</h3>
      <p class="muted">Reports: ${(rex.reports || []).join(", ") || "none"}</p>
      <button id="rex-run">Run weekly (dry-run)</button>`;
  }

  function escapeHtml(s) {
    return String(s ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function formatMessage(content) {
    const blocks = [];
    let text = String(content ?? "");
    text = text.replace(/```(\w*)\n?([\s\S]*?)```/g, (_, _lang, code) => {
      const i = blocks.length;
      blocks.push(`<pre><code>${escapeHtml(code.replace(/\n$/, ""))}</code></pre>`);
      return `\u0000BLOCK${i}\u0000`;
    });
    text = escapeHtml(text);
    text = text.replace(/`([^`\n]+)`/g, "<code>$1</code>");
    text = text.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
    text = text.replace(/(^|[^*])\*([^*\n]+)\*(?!\*)/g, "$1<em>$2</em>");
    text = text.replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener noreferrer">$1</a>');
    blocks.forEach((html, i) => {
      text = text.split(`\u0000BLOCK${i}\u0000`).join(html);
    });
    return text;
  }

  function chat() {
    let currentThreadId = null;
    let selectedTeam = "";
    let selectedRole = "developer";
    let channelId = "web-default";
    let eventSource = null;
    let busy = false;

    setTimeout(async () => {
      const log = document.getElementById("chat-log");
      const form = document.getElementById("chat-form");
      const input = document.getElementById("chat-input");
      const status = document.getElementById("chat-status");
      const threadsEl = document.getElementById("thread-list");
      const targetEl = document.getElementById("chat-target");
      const sendBtn = document.getElementById("chat-send");

      const [teamsData, rolesData, orgData, agentsData] = await Promise.all([
        api("/v1/teams").catch(() => ({ teams: [] })),
        api("/v1/roles").catch(() => ({ roles: [] })),
        api("/v1/org/services").catch(() => ({ services: [] })),
        api("/v1/agents").catch(() => ({ agents: [] }))
      ]);
      const services = orgData.services || [];
      const teams = teamsData.teams || [];
      const roles = rolesData.roles || [];
      let selectedAgent = "";
      let opts = `<option value="role:developer">developer</option>`;
      roles.forEach(r => {
        if (r.id === "developer") return;
        opts += `<option value="role:${r.id}">${r.id}</option>`;
      });
      services.forEach(s => {
        const role = s.orchestrator_role || "developer";
        opts += `<option value="team:${s.team}|${role}">team:${s.id}</option>`;
      });
      teams.forEach(t => {
        if (services.some(s => s.team === t.id || s.id === t.id)) return;
        const role = (t.roles || [])[0] || "developer";
        opts += `<option value="team:${t.id}|${role}">team:${t.id}</option>`;
      });
      (agentsData.agents || []).forEach(a => {
        if (a.enabled === false) return;
        const mode = isolationMode(a.execution);
        opts += `<option value="agent:${a.id}">agent:${a.name || a.id}${mode ? ` · ${mode}` : ""}</option>`;
      });
      targetEl.innerHTML = opts;
      targetEl.value = "role:developer";

      const scrollToBottom = (force = false) => {
        const nearBottom = log.scrollHeight - log.scrollTop - log.clientHeight < 80;
        if (force || nearBottom) log.scrollTop = log.scrollHeight;
      };

      const setStatus = (base) => {
        status.dataset.statusBase = base;
        const mode = status.dataset.isolationMode;
        const suffix = mode ? ` · ${mode}` : "";
        status.textContent = `${base}${suffix}`;
      };

      const rememberIsolation = (iso) => {
        const mode = isolationMode(iso);
        if (!mode) return;
        status.dataset.isolationMode = mode;
        status.title = isolationTitle(iso);
        if (status.dataset.statusBase) setStatus(status.dataset.statusBase);
      };

      const applyTarget = () => {
        const v = targetEl.value || "role:developer";
        selectedAgent = "";
        if (v.startsWith("agent:")) {
          selectedAgent = v.slice(6);
          const agent = (agentsData.agents || []).find(x => x.id === selectedAgent);
          selectedTeam = agent?.team || "";
          selectedRole = agent?.role || "developer";
          channelId = `web-agent-${selectedAgent}`;
          if (agent?.execution) rememberIsolation(agent.execution);
        } else if (v.startsWith("team:")) {
          const [team, role] = v.slice(5).split("|");
          selectedTeam = team || "";
          selectedRole = role || "developer";
          channelId = "web-default";
        } else {
          selectedTeam = "";
          selectedRole = v.replace(/^role:/, "") || "developer";
          channelId = "web-default";
        }
      };
      targetEl.onchange = applyTarget;
      applyTarget();

      const upsertMessage = (msg) => {
        if (!msg || msg.type === "hello") return;
        const tid = msg.thread_id || msg.threadId;
        if (tid && currentThreadId && tid !== currentThreadId) return;
        const id = msg.id || `tmp-${Date.now()}`;
        const idSel = String(id).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
        let el = log.querySelector(`[data-msg-id="${idSel}"]`);
        // Reconcile optimistic local-* bubble with the SSE/server user event (different ids).
        if (!el && msg.role === "user" && msg.content) {
          el = [...log.querySelectorAll(".msg[data-msg-id^='local-']")].find(
            (node) => node.dataset.content === msg.content
          );
          if (el) el.dataset.msgId = id;
        }
        const streaming = msg.streaming === true;
        const body = msg.content || (streaming ? "" : "");
        if (msg.isolation) rememberIsolation(msg.isolation);
        const mode = isolationMode(msg.isolation) || status.dataset.isolationMode || "";
        const label = msg.role === "assistant" && streaming && !body
          ? "assistant · thinking"
          : (msg.role || "message");
        if (!el) {
          el = document.createElement("div");
          el.className = `msg${streaming ? " streaming" : ""}`;
          el.dataset.msgId = id;
          el.innerHTML = `<div class="role"></div><div class="msg-body"></div>`;
          log.appendChild(el);
        }
        if (body) el.dataset.content = body;
        el.classList.toggle("streaming", streaming);
        el.querySelector(".role").innerHTML = `${escapeHtml(label)}${
          msg.role === "assistant" && mode ? ` ${isolationBadge({ mode, ...(msg.isolation || {}) })}` : ""
        }`;
        el.querySelector(".msg-body").innerHTML = body
          ? formatMessage(body)
          : (streaming
            ? `<span class="thinking">Thinking…${mode ? ` · <span class="isolation-inline">${escapeHtml(mode)}</span>` : ""}</span>`
            : "");
        scrollToBottom();
      };

      const renderMessages = (messages) => {
        log.innerHTML = (messages || []).map(m =>
          `<div class="msg" data-msg-id="${escapeHtml(m.id || "")}">
            <div class="role">${escapeHtml(m.role)}</div>
            <div class="msg-body">${formatMessage(m.content)}</div>
          </div>`
        ).join("");
        scrollToBottom(true);
      };

      const connectStream = () => {
        if (eventSource) {
          eventSource.close();
          eventSource = null;
        }
        const qs = new URLSearchParams({ channel_id: channelId });
        if (token) qs.set("token", token);
        eventSource = new EventSource(`/v1/chat/stream?${qs}`);
        eventSource.onmessage = (ev) => {
          try {
            const msg = JSON.parse(ev.data);
            upsertMessage(msg);
            if (msg.role === "assistant" && msg.streaming === false) {
              busy = false;
              sendBtn.disabled = false;
              loadThreads();
            }
          } catch (_) { /* ignore */ }
        };
        eventSource.onerror = () => {
          // browser will retry (retry: 1000 from server)
        };
      };

      const loadThreads = async () => {
        const data = await api("/v1/chat/threads?surface=web");
        const threads = data.threads || [];
        const knownCategories = [...new Set(
          threads.map(t => (t.category || "").trim()).filter(Boolean)
        )].sort((a, b) => a.localeCompare(b));
        const catList = document.getElementById("chat-category-list");
        if (catList) {
          catList.innerHTML = knownCategories.map(c => `<option value="${escapeHtml(c)}"></option>`).join("");
        }

        const groups = new Map();
        threads.forEach(t => {
          const key = (t.category || "").trim() || "Uncategorized";
          if (!groups.has(key)) groups.set(key, []);
          groups.get(key).push(t);
        });
        const orderedKeys = [...groups.keys()].sort((a, b) => {
          if (a === "Uncategorized") return 1;
          if (b === "Uncategorized") return -1;
          return a.localeCompare(b);
        });

        let html = `<button type="button" class="thread-item new-chat" id="new-thread">+ New chat</button>`;
        orderedKeys.forEach(key => {
          html += `<div class="thread-group"><h4>${escapeHtml(key)}</h4>`;
          groups.get(key).forEach(t => {
            const active = t.id === currentThreadId ? "active" : "";
            const archived = t.status === "archived" ? "archived" : "";
            const meta = [t.team, t.role].filter(Boolean).join("/") || "agent";
            html += `<button class="thread-item ${active} ${archived}" data-thread="${t.id}" title="${escapeHtml(meta)}">
              <span class="thread-title">${escapeHtml(t.title || t.id.slice(0, 8))}</span>
              <span class="thread-meta">${escapeHtml(meta)}${t.status === "archived" ? " · archived" : ""}</span>
            </button>`;
          });
          html += `</div>`;
        });
        threadsEl.innerHTML = html || `<p class="muted">No threads yet</p>`;
        const newBtn = document.getElementById("new-thread");
        if (newBtn) newBtn.onclick = () => createThread(true);
        threadsEl.querySelectorAll("[data-thread]").forEach(btn => {
          btn.onclick = async () => {
            currentThreadId = btn.dataset.thread;
            await loadThread();
            await loadThreads();
          };
        });
        if (!currentThreadId && threads.length) {
          currentThreadId = threads.find(t => t.status === "active")?.id || threads[0].id;
          await loadThread();
          await loadThreads();
        }
      };

      const syncTargetFromThread = (thread) => {
        if (!thread) return;
        channelId = thread.channel_id || "web-default";
        const agentChannel = thread.channel_id?.match(/^web-agent-(.+)$/);
        if (agentChannel) {
          const agentVal = `agent:${agentChannel[1]}`;
          if ([...targetEl.options].some(o => o.value === agentVal)) targetEl.value = agentVal;
        } else if (thread.team && thread.role) {
          const teamVal = `team:${thread.team}|${thread.role}`;
          if ([...targetEl.options].some(o => o.value === teamVal)) targetEl.value = teamVal;
        } else if (thread.role) {
          const roleVal = `role:${thread.role}`;
          if ([...targetEl.options].some(o => o.value === roleVal)) targetEl.value = roleVal;
        }
        applyTarget();
        const catInput = document.getElementById("chat-category");
        if (catInput) catInput.value = thread.category || "";
      };

      const loadThread = async () => {
        if (!currentThreadId) return;
        const data = await api(`/v1/chat/threads/${currentThreadId}`);
        renderMessages(data.messages || []);
        syncTargetFromThread(data.thread);
        const agent = [data.thread?.team, data.thread?.role].filter(Boolean).join("/") || "—";
        const cat = data.thread?.category ? ` · ${data.thread.category}` : "";
        setStatus(`${data.thread?.title || currentThreadId.slice(0, 8)}${cat} · ${agent}`);
        connectStream();
      };

      const createThread = async (forceNew = true) => {
        applyTarget();
        const category = (document.getElementById("chat-category")?.value || "").trim() || null;
        const created = await api("/v1/chat/threads", {
          method: "POST",
          body: JSON.stringify({
            surface: "web",
            channel_id: channelId || "web-default",
            force_new: forceNew,
            team: selectedTeam || null,
            role: selectedRole || "developer",
            agent_id: selectedAgent || null,
            category,
            title: selectedAgent ? `Chat · ${selectedAgent}` : "New chat"
          })
        });
        currentThreadId = created.thread.id;
        channelId = created.thread.channel_id || channelId || "web-default";
        await loadThreads();
        await loadThread();
      };

      document.getElementById("compress-thread").onclick = async () => {
        if (!currentThreadId) return;
        status.textContent = "Compressing…";
        await api(`/v1/chat/threads/${currentThreadId}/compress`, { method: "POST", body: "{}" });
        await loadThread();
        await loadThreads();
      };

      document.getElementById("delete-thread").onclick = async () => {
        if (!currentThreadId) return;
        const label = status.textContent?.split(" · ")[0] || currentThreadId.slice(0, 8);
        if (!confirm(`Delete conversation “${label}”? This cannot be undone.`)) return;
        await api(`/v1/chat/threads/${currentThreadId}`, { method: "DELETE" });
        currentThreadId = null;
        log.innerHTML = "";
        status.textContent = "select or create a thread";
        const catInput = document.getElementById("chat-category");
        if (catInput) catInput.value = "";
        await loadThreads();
      };

      let categorySaveTimer = null;
      document.getElementById("chat-category").addEventListener("change", async (e) => {
        if (!currentThreadId) return;
        const category = e.target.value.trim() || null;
        await api(`/v1/chat/threads/${currentThreadId}`, {
          method: "PUT",
          body: JSON.stringify({ category })
        });
        await loadThreads();
        await loadThread();
      });
      document.getElementById("chat-category").addEventListener("input", (e) => {
        clearTimeout(categorySaveTimer);
        categorySaveTimer = setTimeout(async () => {
          if (!currentThreadId) return;
          const category = e.target.value.trim() || null;
          await api(`/v1/chat/threads/${currentThreadId}`, {
            method: "PUT",
            body: JSON.stringify({ category })
          });
          await loadThreads();
        }, 600);
      });

      input.addEventListener("keydown", (e) => {
        if (e.key === "Enter" && !e.shiftKey) {
          e.preventDefault();
          form.requestSubmit();
        }
      });
      input.addEventListener("input", () => {
        input.style.height = "auto";
        input.style.height = `${Math.min(input.scrollHeight, 160)}px`;
      });

      form.onsubmit = async (e) => {
        e.preventDefault();
        const content = input.value.trim();
        if (!content || busy) return;
        input.value = "";
        input.style.height = "";
        applyTarget();
        if (!currentThreadId) await createThread(true);
        busy = true;
        sendBtn.disabled = true;
        upsertMessage({
          id: `local-${Date.now()}`,
          role: "user",
          content,
          thread_id: currentThreadId
        });
        try {
          await api(`/v1/chat/threads/${currentThreadId}/messages`, {
            method: "POST",
            body: JSON.stringify({
              content,
              team: selectedTeam || null,
              role: selectedRole || "developer"
            })
          });
          // stream events fill the assistant bubble; fallback refresh if SSE stalls
          setTimeout(() => { if (busy) loadThread(); }, 12000);
        } catch (err) {
          busy = false;
          sendBtn.disabled = false;
          upsertMessage({
            id: `err-${Date.now()}`,
            role: "assistant",
            content: `Error: ${err.message}`,
            streaming: false,
            thread_id: currentThreadId
          });
        }
        await loadThreads();
      };

      connectStream();
      loadThreads();
    }, 0);

    return `<div class="chat-page">
      <div class="chat-header">
        <div>
          <h2>Chat</h2>
          <p class="muted" id="chat-status">select or create a thread</p>
          <label class="chat-category-label">
            <span>Theme / project</span>
            <input id="chat-category" list="chat-category-list" placeholder="e.g. Atlas, billing, REX" autocomplete="off" />
            <datalist id="chat-category-list"></datalist>
          </label>
        </div>
        <div class="chat-header-actions">
          <button id="compress-thread" type="button" class="secondary" title="Summarize older messages into context">Compress</button>
          <button id="delete-thread" type="button" class="danger" title="Permanently delete this conversation">Delete</button>
        </div>
      </div>
      <div class="chat-layout">
        <div class="thread-list" id="thread-list"></div>
        <div class="chat">
          <div class="chat-log" id="chat-log"></div>
          <form id="chat-form" class="chat-compose">
            <textarea id="chat-input" rows="1" placeholder="Message… (Enter send · Shift+Enter newline)" autocomplete="off"></textarea>
            <div class="compose-toolbar">
              <select id="chat-target" aria-label="Agent or team"></select>
              <button id="chat-send" type="submit">Send</button>
            </div>
          </form>
        </div>
      </div>
    </div>`;
  }

  async function settings() {
    const [doctor, audit] = await Promise.all([
      api("/v1/system/doctor"),
      api("/v1/system/audit").catch(() => ({ events: [] }))
    ]);
    setTimeout(() => {
      const btn = document.getElementById("save-token");
      const input = document.getElementById("token-input");
      if (btn) btn.onclick = () => {
        localStorage.setItem("atlas_operator_token", input.value.trim());
        location.reload();
      };
      const repair = document.getElementById("doctor-repair");
      if (repair) repair.onclick = async () => {
        const out = await api("/v1/system/doctor/repair?dry_run=1");
        document.getElementById("repair-out").textContent = JSON.stringify(out, null, 2);
      };
    }, 0);
    return `<h2>Settings</h2>
      <p class="muted">Private / small-team: set ATLAS_OPERATOR_TOKEN on the server, paste it here.</p>
      <div class="row" style="max-width:480px">
        <input id="token-input" placeholder="Bearer token" value="${token}" />
        <button id="save-token">Save</button>
      </div>
      <h3>Doctor</h3>
      <pre>${JSON.stringify(doctor, null, 2)}</pre>
      <button id="doctor-repair">Repair dry-run</button>
      <pre id="repair-out" class="muted"></pre>
      <h3>Audit (recent)</h3>
      <pre>${JSON.stringify((audit.events || []).slice(0, 20), null, 2)}</pre>`;
  }

  async function render() {
    await renderNav();
    const main = document.getElementById("main");
    const r = route();
    try {
      if (r === "dashboard") main.innerHTML = await dashboard();
      else if (r === "executions") main.innerHTML = await executions();
      else if (r.startsWith("executions/")) {
        const id = r.slice("executions/".length).split("?")[0];
        main.innerHTML = await executionDetail(id);
      }
      else if (r === "missions") main.innerHTML = await missions();
      else if (r === "approvals") main.innerHTML = await approvals();
      else if (r === "governance") main.innerHTML = await governance();
      else if (r === "llm") main.innerHTML = await llmPage();
      else if (r === "privacy") main.innerHTML = await privacyPage();
      else if (r === "org") main.innerHTML = await orgPage();
      else if (r === "agents") main.innerHTML = await agentsPage();
      else if (r.startsWith("agents/")) main.innerHTML = await agentDetail(r.split("/")[1]);
      else if (r === "memory") main.innerHTML = await memoryPage();
      else if (r === "workspaces") main.innerHTML = await workspacesPage();
      else if (r === "plugins") main.innerHTML = await plugins();
      else if (r.startsWith("plugin/")) main.innerHTML = await pluginPanel(r.split("/")[1]);
      else if (r === "mcp-apps") main.innerHTML = await mcpAppsPage();
      else if (r === "improve") main.innerHTML = await improve();
      else if (r === "chat") main.innerHTML = chat();
      else if (r === "settings") main.innerHTML = await settings();
      else main.innerHTML = await dashboard();
    } catch (e) {
      main.innerHTML = `<h2>Error</h2><p class="error">${e.message}</p><p class="muted">Check token in Settings if auth is enabled.</p>`;
    }
  }

  window.addEventListener("hashchange", render);
  render();
})();
