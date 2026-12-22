/* Startup and accessible table adaptation */
(async function boot() {
  const saved = localStorage.getItem('pandora.admin.token');
  if (!saved) return;
  try {
    // Verify the saved session first; the console is only entered for a real authenticated identity.
    const response = await fetch('/api/v1/auth/session', { headers: { Authorization: 'Bearer ' + saved } });
    if (!response.ok) { localStorage.removeItem('pandora.admin.token'); return; }
    const me = await response.json();
    state.token = saved;
    state.user = { displayName: me.displayName, accountType: me.accountType, role: me.role, mustChangePassword: me.mustChangePassword };
    state.sessionPurpose = me.sessionPurpose === 'hr' ? 'hr' : 'app';
    const allowed = state.sessionPurpose === 'hr' ? me.accountType === 'employee' : me.accountType === 'admin';
    if (!allowed) {
      state.token = null;state.user = null;state.sessionPurpose = 'app';
      localStorage.removeItem('pandora.admin.token'); return;
    }
    enterConsole();
  } catch (error) {
    state.token = null;state.user = null;state.sessionPurpose = 'app';
    localStorage.removeItem('pandora.admin.token');
  }
})();

// Adapt all current management tables without changing their data or actions.
(function labelManagementTables() {
  const observer = new MutationObserver(label);
  function label() {
    observer.disconnect();
    document.querySelectorAll('table').forEach(table => {
      table.setAttribute('role','table');
      const headings = Array.from(table.querySelectorAll('thead th'), heading => {
        heading.scope = 'col';
        heading.setAttribute('role','columnheader');
        if (!heading.textContent.trim()) heading.textContent = '操作';
        return heading.textContent.trim();
      });
      table.querySelectorAll('tbody tr').forEach(row => {
        row.setAttribute('role','row');
        Array.from(row.cells).forEach((cell,index) => {
          cell.setAttribute('role','cell');
          cell.dataset.label = headings[index] || '内容';
          if (cell.querySelector(':scope > .cell-value')) return;
          const value = document.createElement('div'); value.className = 'cell-value';
          value.append(...Array.from(cell.childNodes)); cell.appendChild(value);
        });
      });
    });
    observer.observe(document.body,{childList:true,subtree:true});
  }
  label();
})();
