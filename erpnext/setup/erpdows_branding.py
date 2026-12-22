# ERPDOWS presentation defaults; upstream ERPNext identifiers and license stay unchanged.
import frappe

BRAND = "ERPDOWS"
ASSETS = "/assets/erpnext/images/"
MARK = ASSETS + "erpdows-mark.svg"
WORDMARK = ASSETS + "erpdows-wordmark.svg"
ALLOWED_LANGUAGES = ("ar", "en")
LEGACY_NAMES = ("", "Frappe", "ERPNext", "Mixiom", "Mixiom ERP")
LEGACY_LOGOS = (
	"",
	"/assets/frappe/images/frappe-framework-logo.svg",
	"/assets/frappe/images/frappe-logo.svg",
	"/assets/frappe/images/frappe-favicon.svg",
	ASSETS + "erpnext-logo.svg",
	ASSETS + "erpnext-favicon.svg",
	ASSETS + "v16/erpnext.svg",
)
BRAND_HTML = '<img src="' + WORDMARK + '" alt="ERPDOWS" width="126" height="32">'


def _replace_default(doctype, field, value, legacy):
	"""Replace only recognized upstream defaults; keep site-specific logos and names."""
	current = frappe.db.get_single_value(doctype, field)
	if current != value and (not current or current in legacy):
		frappe.db.set_single_value(doctype, field, value)
		return True
	return False


def apply_brand_defaults():
	"""Install/migrate settings for the ERPDOWS product on this ERPNext site.

	No business records, roles, credentials or User.language values are changed.
	Only presentation settings and the enabled language catalog are managed.
	"""
	# Validate prerequisites before changing any settings, including on a fresh site.
	languages = frappe.get_all("Language", fields=["name", "enabled"])
	if not set(ALLOWED_LANGUAGES).issubset({row.name for row in languages}):
		frappe.throw("ERPDOWS requires the standard Arabic and English Language records.")

	changed = False
	for doctype, field, value, legacy in (
		("System Settings", "app_name", BRAND, LEGACY_NAMES),
		("Website Settings", "app_name", BRAND, LEGACY_NAMES),
		("Website Settings", "title_prefix", BRAND, LEGACY_NAMES),
		("Website Settings", "app_logo", WORDMARK, LEGACY_LOGOS),
		("Website Settings", "favicon", MARK, LEGACY_LOGOS),
		("Website Settings", "splash_image", MARK, LEGACY_LOGOS),
		("Website Settings", "brand_html", BRAND_HTML, LEGACY_NAMES),
		("Navbar Settings", "app_logo", MARK, LEGACY_LOGOS),
	):
		changed |= _replace_default(doctype, field, value, legacy)

	if not frappe.utils.cint(frappe.db.get_single_value("Website Settings", "show_language_picker")):
		frappe.db.set_single_value("Website Settings", "show_language_picker", 1)
		changed = True


	# Frappe's guest picker and Language Link searches honor the enabled field.
	# Keep every record (and any legacy user preference); only the choices change.
	for row in languages:
		enabled = int(row.name in ALLOWED_LANGUAGES)
		if frappe.utils.cint(row.enabled) != enabled:
			frappe.db.set_value("Language", row.name, "enabled", enabled)
			changed = True

	if frappe.db.get_single_value("System Settings", "language") not in ALLOWED_LANGUAGES:
		frappe.db.set_single_value("System Settings", "language", "en")
		changed = True

	if changed:
		frappe.cache.delete_value("languages_with_name")
		frappe.client_cache.delete_value("languages")
		frappe.clear_cache()
