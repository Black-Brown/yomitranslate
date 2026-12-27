export function createPanel({ onTranslate, onToggle, onSettingsSave, onRefreshStatus, getState }) {
  const root = document.createElement("div");
  root.id = "yomi-root";
  root.setAttribute("data-yomi-ui", "1");
  root.innerHTML = `
    <button id="yomi-fab" class="yomi-fab" title="YomiTranslate" aria-label="Abrir YomiTranslate">訳</button>
    <div id="yomi-panel" class="yomi-panel yomi-hidden" role="dialog" aria-label="YomiTranslate">
      <div class="yomi-header">
        <div class="yomi-title-wrap">
          <div class="yomi-title">YomiTranslate</div>
          <div class="yomi-subtitle">Lectura bilingüe JP → ES</div>
        </div>
        <button id="yomi-close" class="yomi-icon-btn" aria-label="Cerrar">×</button>
      </div>

      <div class="yomi-section">
        <div class="yomi-row yomi-row-between">
          <span class="yomi-label">Estado</span>
          <span id="yomi-status" class="yomi-badge">Listo</span>
        </div>
        <div class="yomi-row yomi-row-between">
          <span class="yomi-label">Proveedor</span>
          <span id="yomi-provider" class="yomi-muted">-</span>
        </div>
        <div class="yomi-row yomi-row-between">
          <span class="yomi-label">Párrafos detectados</span>
          <span id="yomi-count" class="yomi-muted">0</span>
        </div>
      </div>

      <div class="yomi-section yomi-actions">
        <button id="yomi-translate" class="yomi-btn yomi-btn-primary">Traducir capítulo</button>
        <button id="yomi-toggle" class="yomi-btn">Ocultar traducciones</button>
      </div>

      <details class="yomi-section yomi-details">
        <summary>Configuración</summary>
        <label class="yomi-field">
          <span>URL API</span>
          <input id="yomi-api-url" type="text" placeholder="http://127.0.0.1:3000/api/v1" />
        </label>
        <label class="yomi-field">
          <span>Idioma destino</span>
          <input id="yomi-target-lang" type="text" placeholder="es" />
        </label>
        <label class="yomi-field yomi-check">
          <input id="yomi-auto" type="checkbox" />
          <span>Traducir automáticamente al detectar contenido</span>
        </label>
        <div class="yomi-actions yomi-actions-2">
          <button id="yomi-save" class="yomi-btn">Guardar</button>
          <button id="yomi-refresh-status" class="yomi-btn">Probar conexión</button>
        </div>
      </details>

      <div class="yomi-section yomi-footer">
        <div id="yomi-message" class="yomi-message">Selecciona “Traducir capítulo” para empezar.</div>
      </div>
    </div>
  `;

  document.documentElement.appendChild(root);

  const fab = root.querySelector("#yomi-fab");
  const panel = root.querySelector("#yomi-panel");
  const close = root.querySelector("#yomi-close");
  const btnTranslate = root.querySelector("#yomi-translate");
  const btnToggle = root.querySelector("#yomi-toggle");
  const btnSave = root.querySelector("#yomi-save");
  const btnRefresh = root.querySelector("#yomi-refresh-status");
  const apiUrlInput = root.querySelector("#yomi-api-url");
  const targetLangInput = root.querySelector("#yomi-target-lang");
  const autoInput = root.querySelector("#yomi-auto");

  fab.addEventListener("click", () => panel.classList.toggle("yomi-hidden"));
  close.addEventListener("click", () => panel.classList.add("yomi-hidden"));

  btnTranslate.addEventListener("click", async () => {
    await onTranslate();
  });

  btnToggle.addEventListener("click", () => {
    onToggle();
    sync(getState());
  });

  btnSave.addEventListener("click", () => {
    onSettingsSave({
      apiBaseUrl: apiUrlInput.value.trim(),
      targetLanguage: targetLangInput.value.trim() || "es",
      autoTranslate: !!autoInput.checked,
    });
  });

  btnRefresh.addEventListener("click", async () => {
    await onRefreshStatus();
  });

  function sync(state) {
    root.querySelector("#yomi-status").textContent = state.statusLabel || "Listo";
    root.querySelector("#yomi-status").dataset.kind = state.statusKind || "idle";
    root.querySelector("#yomi-provider").textContent = state.providerLabel || "-";
    root.querySelector("#yomi-count").textContent = String(state.detectedCount ?? 0);
    root.querySelector("#yomi-message").textContent = state.message || "";
    btnTranslate.disabled = !!state.busy;
    btnTranslate.textContent = state.busy ? "Traduciendo..." : "Traducir capítulo";
    btnToggle.textContent = state.showTranslations ? "Ocultar traducciones" : "Mostrar traducciones";
    apiUrlInput.value = state.settings?.apiBaseUrl || "";
    targetLangInput.value = state.settings?.targetLanguage || "es";
    autoInput.checked = !!state.settings?.autoTranslate;
  }

  return { root, sync, panel, fab };
}
