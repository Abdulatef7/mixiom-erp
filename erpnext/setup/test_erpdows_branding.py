"""Unit checks for the narrowly scoped ERP brand migration."""
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from erpnext.setup import erpdows_branding as branding


class TestErpdowsBranding(unittest.TestCase):
	def test_defaults_and_supported_languages_are_idempotent(self):
		settings = {
			("System Settings", "app_name"): "ERPNext",
			("Website Settings", "app_name"): "Frappe",
			("System Settings", "language"): "ar",
			("Website Settings", "app_logo"): "/files/company-owned.svg",
		}
		rows = [SimpleNamespace(name="ar", enabled=0), SimpleNamespace(name="en", enabled=1),
			SimpleNamespace(name="fr", enabled=1)]
		mock = MagicMock()
		mock.utils.cint.side_effect = lambda value: int(value or 0)
		mock.db.get_single_value.side_effect = lambda *key: settings.get(key)
		mock.db.set_single_value.side_effect = lambda dt, field, val: settings.__setitem__((dt, field), val)
		mock.get_all.return_value = rows

		def change_language(dt, name, field, value):
			self.assertEqual((dt, field), ("Language", "enabled"))
			next(row for row in rows if row.name == name).enabled = value

		mock.db.set_value.side_effect = change_language
		with patch.object(branding, "frappe", mock):
			branding.apply_brand_defaults()
			self.assertEqual(settings["System Settings", "app_name"], "ERPDOWS")
			self.assertEqual(settings["Website Settings", "app_name"], "ERPDOWS")
			self.assertEqual(settings["Website Settings", "app_logo"], "/files/company-owned.svg")
			self.assertEqual(settings["System Settings", "language"], "ar")
			self.assertEqual(settings["Website Settings", "show_language_picker"], 1)
			self.assertEqual({row.name for row in rows if row.enabled}, {"ar", "en"})
			writes = mock.db.set_single_value.call_count, mock.db.set_value.call_count
			branding.apply_brand_defaults()
			self.assertEqual(writes, (mock.db.set_single_value.call_count, mock.db.set_value.call_count))
			self.assertEqual(mock.clear_cache.call_count, 1)

	def test_custom_brand_is_not_replaced(self):
		mock = MagicMock()
		mock.db.get_single_value.return_value = "Customer brand"
		with patch.object(branding, "frappe", mock):
			self.assertFalse(branding._replace_default("Website Settings", "app_name", branding.BRAND, branding.LEGACY_NAMES))
			mock.db.set_single_value.assert_not_called()


	def test_missing_language_fails_before_any_writes(self):
		mock = MagicMock()
		mock.get_all.return_value = [SimpleNamespace(name="en", enabled=1)]
		mock.throw.side_effect = RuntimeError("missing language")
		with patch.object(branding, "frappe", mock):
			with self.assertRaisesRegex(RuntimeError, "missing language"):
				branding.apply_brand_defaults()
		mock.db.set_single_value.assert_not_called()
		mock.db.set_value.assert_not_called()
		mock.clear_cache.assert_not_called()

	def test_unsupported_default_language_falls_back_to_english(self):
		mock = MagicMock()
		mock.utils.cint.side_effect = lambda value: int(value or 0)
		mock.get_all.return_value = [
			SimpleNamespace(name="ar", enabled=1),
			SimpleNamespace(name="en", enabled=1),
		]
		mock.db.get_single_value.side_effect = lambda dt, field: (
			"fr" if (dt, field) == ("System Settings", "language") else None
		)
		with patch.object(branding, "frappe", mock):
			branding.apply_brand_defaults()
		mock.db.set_single_value.assert_any_call("System Settings", "language", "en")
		mock.db.set_value.assert_not_called()
