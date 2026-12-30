import datetime as dt
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from email.message import EmailMessage
from email.utils import format_datetime
import mailru_local as m

def msg(subject="Скидки сегодня", date=None):
    e=EmailMessage()
    e["Subject"]=subject
    e["From"]="Shop <shop@example.com>"
    e["Date"]=format_datetime(date or dt.datetime.now(dt.timezone.utc)-dt.timedelta(days=45))
    e["List-Unsubscribe"]="<https://example.com/unsubscribe>"
    e.set_content("Test body")
    return e.as_bytes()

class FakeIMAP:
    capabilities=("IMAP4REV1",)
    def __init__(self): self.calls=[]
    def select(self,name,readonly=True):
        self.calls.append(("select",name,readonly))
        return "OK",[b"3"]
    def response(self,name): return "UIDVALIDITY",[b"123"]
    def uid(self,op,*args):
        self.calls.append((op,*args))
        if op=="SEARCH": return "OK",[b"1 2 3"]
        if op=="FETCH":
            out=[]
            for n in args[0].split(","):
                raw=msg("Скидки сегодня" if n!="2" else "Заказ и оплата")
                if "HEADER.FIELDS" in args[1]:
                    # Deliberately put UID, flags, and size after the literal.
                    out.extend([(b"1 (BODY[HEADER] {30}",raw), f" UID {n} FLAGS (\\Seen) RFC822.SIZE {len(raw)})".encode()])
                else:
                    out.extend([(f"1 (UID {n} BODY[] {{30}}".encode(),raw),b")"])
            return "OK",out
        raise AssertionError("Unexpected operation: "+op)

class MailTests(unittest.TestCase):
    def test_watch_initial_checkpoint_skips_history(self):
        class C:
            calls=[]
            def list(self): return "OK",[b'(\\HasNoChildren) "/" "INBOX"',b'(\\HasNoChildren) "/" "Spam"']
            def select(self,name,readonly=True): self.calls.append((name,readonly)); return "OK",[b"10"]
            def response(self,name): return "UIDVALIDITY",[b"123"]
            def uid(self,op,*args):
                if op=="SEARCH": return "OK",[b"1 2 3 4 5 6 7 8 9 10"]
                raise AssertionError("initial checkpoint must not fetch message headers")
        with tempfile.TemporaryDirectory() as d, patch.object(m,"WATCH_STATE",Path(d)/"watch.json"), patch.object(m,"config_email",return_value="x@list.ru"):
            report=m.watch_once(C())
            self.assertTrue(all(x["initial_window"] and x["new_checked"]==0 for x in report["folders"]))
            state=json.loads((Path(d)/"watch.json").read_text())
            self.assertEqual(state["folders"]["INBOX"]["last_uid"],10)

    def test_notification_deduplicates_message_id(self):
        row={"Message-ID":"<one@example>","Subject":"Refund issued","From":"shop@example.com","recommendation":"важное или требующее проверки"}
        report={"folders":[{"messages":[row]}]}
        with tempfile.TemporaryDirectory() as d, patch.object(m,"MONITOR_STATE",Path(d)/"monitor.json") as state_path, patch("mailru_local.subprocess.run") as run:
            state_path.write_text(json.dumps({"notified_message_ids":[]}))
            self.assertEqual(m.notify_important(report),1)
            self.assertEqual(m.notify_important(report),0)
            self.assertEqual(run.call_count,1)
    def test_utf7(self):
        for name in ['INBOX','Архив & документы','日本語','A "B"']:
            self.assertEqual(m.imap_utf7_decode(m.imap_utf7_encode(name)),name)
        with self.assertRaises(m.MailError): m.mailbox_name("a\r\nBAD")
    def test_list(self):
        value=m.parse_list_line(('(\\HasNoChildren) "/" "'+m.imap_utf7_encode("Архив")+'"').encode())
        self.assertEqual(value["name"],"Архив")
        self.assertTrue(value["selectable"])
    def test_search_readonly(self):
        c=FakeIMAP()
        out=m.search_headers(c,subject="скидки",limit=1,scan_limit=2)
        self.assertEqual(out["messages"][0]["uid"],3)
        self.assertEqual(out["headers_scanned"],2)
        self.assertTrue(out["scan_truncated"])
        self.assertEqual(c.calls[0],("select",'"INBOX"',True))
        self.assertIn("BODY.PEEK",c.calls[-1][-1])
    def test_read(self):
        c=FakeIMAP()
        out=m.read_message(c,"INBOX",3,123)
        self.assertIn("Test body",out["body"])
        self.assertTrue(out["untrusted_content"])
        self.assertTrue(all(call[2] for call in c.calls if call[0]=="select"))
    def test_uidvalidity_mismatch(self):
        c=FakeIMAP()
        with self.assertRaises(m.MailError): m.read_message(c,"INBOX",3,456)
        self.assertEqual(len(c.calls),1)
    def test_no_move_fallback(self):
        c=FakeIMAP()
        with self.assertRaises(m.MailError): m.move(c,"INBOX",3,123,"Trash")
        self.assertNotIn("MOVE",[x[0] for x in c.calls])
        self.assertNotIn("COPY",[x[0] for x in c.calls])
    def test_consent_noninteractive(self):
        with patch.object(m.sys.stdin,"isatty",return_value=False):
            with self.assertRaises(m.MailError): m.confirm_action("test")
    def test_classification(self):
        c=FakeIMAP()
        results=m.audit(c)
        d={x["uid"]:x["recommendation"] for x in results["messages"]}
        self.assertIn("кандидат",d[3])
        self.assertIn("важное",d[2])
    def test_priority_senders(self):
        for sender in ["Red Wing", "House of Bruar", "SmartPosti", "DHL", "UPS", "GIVI", "Motor-sklep", "Coffman's", "CDEK"]:
            self.assertIn("важное",m.classify({"From":sender,"Subject":"Update","flagged":False,"read":True,"list_unsubscribe_present":False,"Date":""}),sender)
    def test_html(self):
        p=m.TextOnly()
        p.feed("<head>hidden</head><p>Visible &amp; text</p><script>do bad</script>")
        self.assertEqual(p.text(),"Visible & text")
    def test_email_validation(self):
        self.assertEqual(m.validate_email("user@list.ru"),"user@list.ru")
        for bad in ["name <a@b.ru>","a@b.ru, c@d.ru","a@b.ru\nBcc: x@y.ru"]:
            with self.assertRaises(m.MailError): m.validate_email(bad)

if __name__=="__main__": unittest.main()
