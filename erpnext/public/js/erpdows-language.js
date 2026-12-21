// The Desk shortcut uses exactly the same authenticated User API as My Settings.
// Website/login uses Frappe's own enabled-language picker and preferred_language cookie.
const supported = ["ar", "en"];
let saving = false;

export function nextLanguage(language) {
	return String(language || "en").toLowerCase().split(/[-_]/)[0] === "ar" ? "en" : "ar";
}

function addSwitch() {
	const f = window.frappe;
	const sidebar = document.querySelector(".body-sidebar-bottom");
	if (!sidebar || !f?.boot || !f.session?.user || f.session.user === "Guest") return;
	if (sidebar.querySelector(".erpdows-language-switch")) return;

	const actor = f.session.user;
	const current = f.boot.lang || document.documentElement.lang || "en";
	const target = nextLanguage(current);
	const button = document.createElement("button");
	button.className = "erpdows-language-switch";
	button.type = "button";
	button.disabled = saving;
	button.lang = target;
	const fullLabel = document.createElement("span");
	fullLabel.className = "erpdows-language-label";
	fullLabel.textContent = target === "ar" ? "العربية" : "English";
	const shortLabel = document.createElement("span");
	shortLabel.className = "erpdows-language-short";
	shortLabel.textContent = target.toUpperCase();
	shortLabel.setAttribute("aria-hidden", "true");
	button.append(fullLabel, shortLabel);
	button.setAttribute("aria-label", target === "ar" ? "التبديل إلى العربية" : "Switch to English");
	button.setAttribute("title", button.getAttribute("aria-label"));

	async function switchLanguage() {
		if (saving || button.disabled || f.session.user !== actor || !supported.includes(target)) return;
		saving = true;
		button.disabled = true;
		try {
			// Never accept a username or another field from the UI.
			await f.db.set_value("User", actor, "language", target);
			window.location.reload();
		} catch (err) {
			saving = false;
			button.disabled = false;
			// A context change may have mounted a new shortcut during the request.
			const activeButton = document.querySelector(".erpdows-language-switch");
			if (activeButton) activeButton.disabled = false;
			f.msgprint(
				target === "ar"
					? "Unable to save language. Please try again."
					: "تعذر حفظ اللغة. يرجى المحاولة مرة أخرى."
			);
		}
	}

	button.addEventListener("click", () => {
		if (saving || button.disabled || f.session.user !== actor) return;
		if (window.cur_frm?.is_dirty?.()) {
			f.confirm(
				target === "ar"
					? "Changing language reloads this page. Continue without saving?"
					: "سيؤدي تغيير اللغة إلى إعادة تحميل الصفحة. هل تريد المتابعة دون حفظ؟",
				switchLanguage
			);
		} else {
			switchLanguage();
		}
	});
	sidebar.prepend(button);
}

function start() {
	addSwitch();
	// The v17 sidebar is rebuilt when switching app contexts. Reattach once per instance.
	let scheduled = false;
	const observer = new MutationObserver(() => {
		if (scheduled) return;
		scheduled = true;
		requestAnimationFrame(() => {
			scheduled = false;
			addSwitch();
		});
	});
	observer.observe(document.body, { childList: true, subtree: true });
}

if (typeof document !== "undefined") {
	if (document.readyState === "loading") {
		document.addEventListener("DOMContentLoaded", start, { once: true });
	} else {
		start();
	}
}
