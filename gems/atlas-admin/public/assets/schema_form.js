/* global window */
window.AtlasSchemaForm = (() => {
  function getPath(obj, path) {
    return path.split(".").reduce((acc, key) => (acc == null ? undefined : acc[key]), obj);
  }

  function setPath(obj, path, value) {
    const keys = path.split(".");
    let cur = obj;
    keys.slice(0, -1).forEach((k) => {
      if (cur[k] == null || typeof cur[k] !== "object") cur[k] = {};
      cur = cur[k];
    });
    cur[keys[keys.length - 1]] = value;
  }

  function fieldId(sectionId, path) {
    return `sf-${sectionId}-${path.replace(/\./g, "-")}`;
  }

  function renderField(sectionId, field, data) {
    const path = field.path;
    const value = getPath(data, path);
    const id = fieldId(sectionId, path);
    const label = field.label || path;

    if (field.widget === "textarea" || field.type === "object") {
      const raw = value == null ? "{}" : JSON.stringify(value, null, 2);
      return `<label class="sf-label">${label}</label>
        <textarea class="sf-input" id="${id}" data-path="${path}" data-type="json" rows="6">${escapeHtml(raw)}</textarea>`;
    }
    if (field.type === "boolean") {
      return `<label class="sf-label"><input type="checkbox" id="${id}" data-path="${path}" data-type="boolean" ${value ? "checked" : ""}/> ${label}</label>`;
    }
    if (field.type === "enum") {
      const opts = (field.options || []).map(o =>
        `<option value="${escapeHtml(o)}" ${String(value) === String(o) ? "selected" : ""}>${escapeHtml(o)}</option>`
      ).join("");
      return `<label class="sf-label">${label}</label>
        <div class="sf-select-wrap">
          <select class="sf-input sf-select" id="${id}" data-path="${path}" data-type="string">${opts}</select>
        </div>`;
    }
    if (field.type === "number") {
      return `<label class="sf-label">${label}</label>
        <input class="sf-input" type="number" id="${id}" data-path="${path}" data-type="number" value="${value ?? ""}"/>`;
    }
    if (field.type === "list") {
      const arr = Array.isArray(value) ? value : [];
      if (field.itemType === "string") {
        return `<label class="sf-label">${label}</label>
          <textarea class="sf-input" id="${id}" data-path="${path}" data-type="string-list" rows="4">${escapeHtml(arr.join("\n"))}</textarea>
          <p class="muted">One item per line</p>`;
      }
      return `<label class="sf-label">${label}</label>
        <textarea class="sf-input" id="${id}" data-path="${path}" data-type="json" rows="8">${escapeHtml(JSON.stringify(arr, null, 2))}</textarea>`;
    }
    if (field.type === "map" && field.keyEnum) {
      const map = value && typeof value === "object" ? value : {};
      const vf = (field.valueFields && field.valueFields[0]) || { path: "default", type: "string" };
      const rows = field.keyEnum.map((key) => {
        const nested = map[key] || {};
        const v = nested[vf.path] ?? nested.default ?? "";
        const fid = `${id}-${key}`;
        if (vf.type === "enum") {
          const opts = (vf.options || []).map(o =>
            `<option value="${escapeHtml(o)}" ${String(v) === String(o) ? "selected" : ""}>${escapeHtml(o)}</option>`
          ).join("");
          return `<tr><td>${escapeHtml(key)}</td><td><div class="sf-select-wrap"><select class="sf-input sf-select" id="${fid}" data-map-key="${escapeHtml(key)}" data-map-path="${path}" data-value-path="${vf.path}" data-type="string">${opts}</select></div></td></tr>`;
        }
        return `<tr><td>${escapeHtml(key)}</td><td><input class="sf-input" id="${fid}" data-map-key="${escapeHtml(key)}" data-map-path="${path}" data-value-path="${vf.path}" data-type="string" value="${escapeHtml(v)}"/></td></tr>`;
      }).join("");
      return `<label class="sf-label">${label}</label>
        <table class="sf-map"><thead><tr><th>Key</th><th>${escapeHtml(vf.label || vf.path)}</th></tr></thead><tbody>${rows}</tbody></table>`;
    }
    return `<label class="sf-label">${label}</label>
      <input class="sf-input" id="${id}" data-path="${path}" data-type="string" value="${escapeHtml(value ?? "")}"/>`;
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function collectSection(sectionEl, section, originalData) {
    const data = JSON.parse(JSON.stringify(originalData || {}));
    sectionEl.querySelectorAll("[data-path]").forEach((el) => {
      const path = el.getAttribute("data-path");
      const type = el.getAttribute("data-type");
      let value;
      if (type === "boolean") value = el.checked;
      else if (type === "number") value = el.value === "" ? null : Number(el.value);
      else if (type === "json") value = JSON.parse(el.value || "{}");
      else if (type === "string-list") value = el.value.split("\n").map(s => s.trim()).filter(Boolean);
      else value = el.value;
      setPath(data, path, value);
    });
    sectionEl.querySelectorAll("[data-map-path]").forEach((el) => {
      const mapPath = el.getAttribute("data-map-path");
      const key = el.getAttribute("data-map-key");
      const valuePath = el.getAttribute("data-value-path") || "default";
      const map = getPath(data, mapPath) || {};
      map[key] = map[key] || {};
      map[key][valuePath] = el.value;
      setPath(data, mapPath, map);
    });
    return data;
  }

  function renderSection(section, data, { onSave, approvalsHtml }) {
    if (section.widget === "approvals_table") {
      return `<section class="card sf-card" id="section-${section.id}">
        <h3>${escapeHtml(section.title || section.id)}</h3>
        ${approvalsHtml || "<p class='muted'>No approvals widget</p>"}
      </section>`;
    }
    const fields = (section.fields || []).map(f =>
      `<div class="sf-field">${renderField(section.id, f, data)}</div>`
    ).join("");
    return `<section class="card sf-card" id="section-${section.id}" data-section="${section.id}">
      <div class="sf-card-head">
        <h3>${escapeHtml(section.title || section.id)}</h3>
        <div class="row">
          <button type="button" class="secondary" data-raw="${section.id}">Raw JSON</button>
          <button type="button" data-save="${section.id}">Save</button>
        </div>
      </div>
      <div class="sf-fields" data-fields="${section.id}">${fields}</div>
      <textarea class="sf-input hidden" id="raw-${section.id}" rows="12"></textarea>
    </section>`;
  }

  function mount(container, schema, { loadConfig, saveConfig, approvalsHtml }) {
    const sectionData = {};
    const htmlParts = [];

    return (async () => {
      for (const section of schema.sections || []) {
        let data = {};
        if (section.source?.config) {
          const cfg = await loadConfig(section.source.config);
          data = cfg.data || {};
        }
        sectionData[section.id] = data;
        htmlParts.push(renderSection(section, data, { approvalsHtml }));
      }
      container.innerHTML = `<h2>Governance</h2><div class="sf-grid">${htmlParts.join("")}</div>`;

      container.querySelectorAll("[data-save]").forEach((btn) => {
        btn.onclick = async () => {
          const id = btn.getAttribute("data-save");
          const section = schema.sections.find(s => s.id === id);
          const el = container.querySelector(`[data-section="${id}"]`);
          const raw = container.querySelector(`#raw-${id}`);
          let data;
          if (raw && !raw.classList.contains("hidden")) {
            data = JSON.parse(raw.value);
          } else {
            data = collectSection(el, section, sectionData[id]);
          }
          await saveConfig(section.source.config, data);
          sectionData[id] = data;
          btn.textContent = "Saved";
          setTimeout(() => { btn.textContent = "Save"; }, 1200);
        };
      });

      container.querySelectorAll("[data-raw]").forEach((btn) => {
        btn.onclick = () => {
          const id = btn.getAttribute("data-raw");
          const fields = container.querySelector(`[data-fields="${id}"]`);
          const raw = container.querySelector(`#raw-${id}`);
          const section = schema.sections.find(s => s.id === id);
          if (raw.classList.contains("hidden")) {
            const data = collectSection(container.querySelector(`[data-section="${id}"]`), section, sectionData[id]);
            raw.value = JSON.stringify(data, null, 2);
            fields.classList.add("hidden");
            raw.classList.remove("hidden");
            btn.textContent = "Form";
          } else {
            sectionData[id] = JSON.parse(raw.value);
            fields.innerHTML = (section.fields || []).map(f =>
              `<div class="sf-field">${renderField(id, f, sectionData[id])}</div>`
            ).join("");
            raw.classList.add("hidden");
            fields.classList.remove("hidden");
            btn.textContent = "Raw JSON";
          }
        };
      });
    })();
  }

  return { mount, getPath, setPath };
})();
