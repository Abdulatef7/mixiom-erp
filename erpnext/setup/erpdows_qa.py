"""Non-mutating assertions used by the disposable first-install QA workflow."""

import frappe


def assert_first_install():
    """Check real DB settings after installation/migrations. Not a whitelisted API."""
    assert frappe.db.get_single_value("System Settings", "app_name") == "ERPDOWS"
    assert frappe.db.get_single_value("Website Settings", "app_name") == "ERPDOWS"
    assert frappe.db.get_single_value("Website Settings", "app_logo") == "/assets/erpnext/images/erpdows-wordmark.svg"
    assert frappe.utils.cint(frappe.db.get_single_value("Website Settings", "show_language_picker")) == 1
    languages = frappe.get_all("Language", filters={"enabled": 1}, pluck="name")
    assert set(languages) == {"ar", "en"}
    assert frappe.db.get_single_value("System Settings", "language") in ("ar", "en")
    return {"brand": "ERPDOWS", "languages": sorted(languages), "result": "PASS"}
