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


_QA_SOURCE_SITE = "erpdows.test"
_QA_RESTORE_SITE = "erpdows-restore.test"
_QA_RESTORE_MARKER = "ERPDOWS disposable database restore proof"


def write_disposable_restore_marker():
    assert frappe.local.site == _QA_SOURCE_SITE
    assert not frappe.db.exists("ToDo", {"description": _QA_RESTORE_MARKER})
    frappe.get_doc(
        {"doctype": "ToDo", "description": _QA_RESTORE_MARKER, "status": "Open"}
    ).insert()
    return {"marker": "created"}


def assert_disposable_restore_marker(expected=1):
    assert frappe.local.site == _QA_RESTORE_SITE
    expected = int(expected)
    assert expected in (0, 1)
    assert frappe.db.count("ToDo", {"description": _QA_RESTORE_MARKER}) == expected
    return {"marker_count": expected}
