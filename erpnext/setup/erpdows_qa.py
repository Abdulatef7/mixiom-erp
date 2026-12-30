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


def _require_disposable():
    if frappe.local.site != _QA_SOURCE_SITE or frappe.session.user != "Administrator":
        raise RuntimeError("Only the isolated first-install test may run this check")


def check_roles_and_records():
    """Exercise standard roles with synthetic users. Roll back test data."""
    _require_disposable()
    from uuid import uuid4

    token = uuid4().hex[:12]
    sales = f"sales-{token}@example.com"
    buying = f"buying-{token}@example.com"
    try:
        for email, role in ((sales, "Sales User"), (buying, "Purchase Master Manager")):
            frappe.get_doc({
                "doctype": "User", "email": email, "first_name": "Synthetic",
                "user_type": "System User", "send_welcome_email": 0,
                "roles": [{"role": role}],
            }).insert()
            assert role in frappe.get_roles(email)
            assert "System Manager" not in frappe.get_roles(email)

        frappe.set_user(sales)
        assert frappe.has_permission("Lead", "create")
        assert not frappe.has_permission("Purchase Order", "create")
        assert not frappe.has_permission("User", "create")
        lead = frappe.get_doc({
            "doctype": "Lead", "first_name": "ERPDOWS", "last_name": token,
            "company_name": "Synthetic " + token,
        }).insert()
        lead.status = "Do Not Contact"
        lead.save()
        assert lead.reload().status == "Do Not Contact"

        frappe.set_user(buying)
        assert frappe.has_permission("Supplier", "create")
        assert not frappe.has_permission("Lead", "create")
        assert not frappe.has_permission("User", "create")
        supplier = frappe.get_doc({
            "doctype": "Supplier", "supplier_name": "Synthetic " + token,
            "supplier_type": "Company",
        }).insert()
        supplier.disabled = 1
        supplier.save()
        assert int(supplier.reload().disabled) == 1
    finally:
        frappe.set_user("Administrator")
        frappe.db.rollback()
    return {"synthetic_lead_and_supplier": "PASS", "role_separation": "PASS"}


def _worker_probe(nonce):
    _require_disposable()
    return "processed-" + nonce


def check_workers():
    """Require a completed round trip via Redis and each worker queue."""
    from time import monotonic, sleep
    from uuid import uuid4

    _require_disposable()
    for queue in ("short", "long"):
        nonce = uuid4().hex
        job = frappe.enqueue("erpnext.setup.erpdows_qa._worker_probe",
                             queue=queue, nonce=nonce, timeout=45)
        deadline = monotonic() + 90
        while monotonic() < deadline:
            job.refresh()
            if job.is_failed:
                raise RuntimeError(f"{queue} worker failed")
            if job.is_finished:
                if job.return_value() != "processed-" + nonce:
                    raise RuntimeError(f"{queue} worker returned the wrong result")
                break
            sleep(1)
        else:
            raise RuntimeError(f"{queue} queue did not drain")
    return {"short": "PASS", "long": "PASS"}
