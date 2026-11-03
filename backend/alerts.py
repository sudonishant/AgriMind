"""Single-owner periodic real-camera email alerts for humans and animals."""
from __future__ import annotations
import json, os, re, smtplib, ssl, threading, time
from datetime import datetime, timezone
from email.message import EmailMessage
from typing import Callable
import requests
from database import connection
from gemini_provider import GeminiProvider, GeminiProviderError

EMAIL_RE = re.compile(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$")
MAX_IMAGE = 5 * 1024 * 1024

def valid_email(email):
    return isinstance(email, str) and len(email) <= 254 and not any(c in email for c in '\r\n') and bool(EMAIL_RE.fullmatch(email.strip()))

def init_alert_db():
    with connection() as c:
        c.executescript('''
        CREATE TABLE IF NOT EXISTS alert_subscriptions (recipient_email TEXT PRIMARY KEY COLLATE NOCASE, enabled INTEGER NOT NULL DEFAULT 0, consent_periodic_ai INTEGER NOT NULL DEFAULT 0, last_error TEXT, last_detection_at TEXT, last_email_at TEXT);
        CREATE TABLE IF NOT EXISTS alert_deliveries (event_kind TEXT PRIMARY KEY, delivered_at REAL NOT NULL);
        ''')

def smtp_configured():
    mode=os.getenv('SMTP_SECURITY','starttls').strip().upper()
    return bool(os.getenv('SMTP_HOST','').strip() and os.getenv('SMTP_USERNAME') and os.getenv('SMTP_PASSWORD') and valid_email(os.getenv('SMTP_FROM','')) and os.getenv('SMTP_PORT','').isdigit() and mode in {'SSL','STARTTLS'})

def send_mail(to, subject, body):
    if not smtp_configured(): raise RuntimeError('smtp_not_configured')
    host=os.environ['SMTP_HOST']; port=int(os.environ['SMTP_PORT']); mode=os.getenv('SMTP_SECURITY','starttls').upper()
    msg=EmailMessage(); msg['From']=os.environ['SMTP_FROM']; msg['To']=to; msg['Subject']=subject; msg.set_content(body)
    ctx=ssl.create_default_context()
    try:
        if mode=='SSL':
            with smtplib.SMTP_SSL(host,port,timeout=12,context=ctx) as s: s.login(os.environ['SMTP_USERNAME'],os.environ['SMTP_PASSWORD']); s.send_message(msg)
        else:
            with smtplib.SMTP(host,port,timeout=12) as s: s.ehlo(); s.starttls(context=ctx); s.ehlo(); s.login(os.environ['SMTP_USERNAME'],os.environ['SMTP_PASSWORD']); s.send_message(msg)
    except Exception as exc:
        raise RuntimeError('smtp_delivery_failed') from exc

def interval_seconds():
    try: return max(30,min(3600,int(os.getenv('ALERTS_INTERVAL_SECONDS','60'))))
    except ValueError: return 60

def cooldown_seconds():
    try: return max(1,min(86400,int(os.getenv('ALERTS_COOLDOWN_SECONDS','300'))))
    except ValueError: return 300

def configured_vision():
    if os.getenv('AGRIMIND_ALERT_CLASSIFIER','').strip().lower()=='local_scan': return True
    provider=os.getenv('AGRIMIND_AI_PROVIDER','gemini').strip().lower()
    if provider=='gemini': return GeminiProvider().configured
    return provider=='openrouter' and bool(os.getenv('OPENROUTER_API_KEY','').strip() and os.getenv('OPENROUTER_VISION_MODEL','').strip())

def classify_image(image: bytes) -> dict:
    if os.getenv('AGRIMIND_ALERT_CLASSIFIER','').strip().lower()=='local_scan':
        if not isinstance(image,bytes) or not image.startswith(b'\xff\xd8\xff') or not image.endswith(b'\xff\xd9') or len(image)>MAX_IMAGE: raise RuntimeError('invalid_camera_frame')
        try:
            import scan_preview
            scan=scan_preview.read_scan(os.getenv('EDGE_SCAN_PATH','/run/agrimind-edge/scan.json'))
            age=(datetime.now(timezone.utc)-scan_preview.parse_utc(scan['captured_at'])).total_seconds()
            if age>5: raise ValueError('stale local scan')
            detections=scan['detections']
            return {'humans':any(item['kind']=='human' for item in detections),
                    'animals':list(dict.fromkeys(item['label'] for item in detections if item['kind']=='animal'))}
        except Exception: raise RuntimeError('vision_unavailable') from None
    if not configured_vision(): raise RuntimeError('vision_not_configured')
    key=os.getenv('OPENROUTER_API_KEY',''); model=os.getenv('OPENROUTER_VISION_MODEL','')
    if not isinstance(image,bytes) or not image.startswith(b'\xff\xd8\xff') or not image.endswith(b'\xff\xd9') or len(image)>MAX_IMAGE: raise RuntimeError('invalid_camera_frame')
    prompt=('Classify visible presence in this real camera image. Look for any human and any animal species, not only common benchmark/COCO species; if an animal is visible but its species cannot be identified, include "unknownanimal". Do not identify people or faces and do not infer intent. Return ONLY a JSON object with exactly keys humans (boolean) and animals (array of short species-name strings). No markdown.')
    if os.getenv('AGRIMIND_AI_PROVIDER','gemini').strip().lower()=='gemini':
        try: obj=GeminiProvider().generate(prompt,jpeg=image,json_output=True,max_output_tokens=400)
        except GeminiProviderError: raise RuntimeError('vision_unavailable') from None
    else:
        try:
            r=requests.post('https://openrouter.ai/api/v1/chat/completions',headers={'Authorization':f'Bearer {key}','Content-Type':'application/json'},json={'model':model,'temperature':0,'max_tokens':180,'response_format':{'type':'json_object'},'messages':[{'role':'user','content':[{'type':'text','text':prompt},{'type':'image_url','image_url':{'url':'data:image/jpeg;base64,'+__import__('base64').b64encode(image).decode('ascii')}}]}]},timeout=(3,20))
        except requests.RequestException as e: raise RuntimeError('vision_unavailable') from e
        if r.status_code>=400: raise RuntimeError('vision_unavailable')
        try:
            obj=r.json()['choices'][0]['message']['content']
            if isinstance(obj,list): obj=''.join(p.get('text','') for p in obj if isinstance(p,dict))
        except (ValueError,KeyError,TypeError,IndexError): raise RuntimeError('invalid_classifier_response') from None
    try:
        parsed=json.loads(obj)
        if not isinstance(parsed,dict) or set(parsed)!={'humans','animals'} or type(parsed['humans']) is not bool or not isinstance(parsed['animals'],list) or any(not isinstance(x,str) or not x.strip() or len(x)>80 for x in parsed['animals']): raise ValueError()
        return {'humans':parsed['humans'],'animals':list(dict.fromkeys(x.strip() for x in parsed['animals']))}
    except (ValueError,KeyError,TypeError,IndexError): raise RuntimeError('invalid_classifier_response')

def readiness(real_camera: bool):
    return {'smtp':smtp_configured(),'vision':configured_vision(),'camera':bool(real_camera)}

class AlertService:
    def __init__(self): self.stop_event=threading.Event(); self.thread=None; self.lock=threading.Lock(); self.active_check=False
    def start(self):
        if self.thread and self.thread.is_alive(): return
        self.stop_event.clear(); self.thread=threading.Thread(target=self._run,name='agrimind-alert-monitor',daemon=True); self.thread.start()
    def stop(self):
        self.stop_event.set()
        if self.thread: self.thread.join(timeout=2)
    def _run(self):
        while not self.stop_event.wait(interval_seconds()):
            try:
                with connection() as c: row=c.execute('SELECT 1 FROM alert_subscriptions WHERE enabled=1 AND consent_periodic_ai=1 LIMIT 1').fetchone()
                if not row or not all(readiness(real_camera=bool(os.getenv('AGRIMIND_PI_EDGE_URL') and os.getenv('AGRIMIND_PI_TOKEN') and os.getenv('AGRIMIND_MODE','simulation').lower()=='hardware')).values()): continue
                self.check(get_frame, recipient_email=None, manual=False)
            except Exception: pass
    def check(self, frame_fn: Callable[[],bytes], recipient_email=None, manual=True):
        with self.lock:
            if self.active_check: raise RuntimeError('check_in_progress')
            self.active_check=True
        try:
            with connection() as c:
                if manual:
                    if not valid_email(recipient_email): raise RuntimeError('recipient_not_configured')
                    row=c.execute('SELECT * FROM alert_subscriptions WHERE recipient_email=? COLLATE NOCASE',(recipient_email.strip(),)).fetchone()
                    if not row or not row['enabled'] or not row['consent_periodic_ai']: raise RuntimeError('alerts_disabled')
                    recipients=[dict(row)]
                else:
                    rows=c.execute('SELECT * FROM alert_subscriptions WHERE enabled=1 AND consent_periodic_ai=1').fetchall()
                    recipients=[dict(r) for r in rows if valid_email(r['recipient_email'])]
            if not recipients: raise RuntimeError('recipient_not_configured')
            if not smtp_configured() or not configured_vision(): raise RuntimeError('alerts_not_ready')
            frame=frame_fn()
            if not isinstance(frame,bytes): raise RuntimeError('camera_unavailable')
            result=classify_image(frame); now=time.time(); detected=[]
            if result['humans']: detected.append(('human','Human presence detected.'))
            for species in result['animals']: detected.append(('animal:'+species.lower(),'Animal detected: '+species+'.'))
            if detected:
                with connection() as c:
                    for rec in recipients: c.execute('UPDATE alert_subscriptions SET last_detection_at=?,last_error=NULL WHERE recipient_email=?',(datetime.now(timezone.utc).isoformat(),rec['recipient_email']))
            sent=0; suppressed=0
            for rec in recipients:
                for kind,description in detected:
                    key=rec['recipient_email'].strip().lower()+'|'+kind
                    with connection() as c: old=c.execute('SELECT delivered_at FROM alert_deliveries WHERE event_kind=?',(key,)).fetchone()
                    if old and now-old['delivered_at']<cooldown_seconds(): suppressed+=1; continue
                    try: send_mail(rec['recipient_email'],'AgriMind camera alert',description+' This is an AI-generated observation, not a guaranteed identification.')
                    except Exception:
                        with connection() as c: c.execute('UPDATE alert_subscriptions SET last_error=? WHERE recipient_email=?',('smtp_delivery_failed',rec['recipient_email']))
                        raise RuntimeError('smtp_delivery_failed')
                    with connection() as c:
                        c.execute('INSERT OR REPLACE INTO alert_deliveries(event_kind,delivered_at) VALUES(?,?)',(key,now))
                        c.execute('UPDATE alert_subscriptions SET last_email_at=?,last_error=NULL WHERE recipient_email=?',(datetime.now(timezone.utc).isoformat(),rec['recipient_email']))
                    sent+=1
            return {'checked':True,'detection':result,'emails_sent':sent,'cooldown_suppressed':suppressed}
        except Exception as exc:
            safe=str(exc) if str(exc) in {'vision_not_configured','vision_unavailable','invalid_classifier_response','invalid_camera_frame','camera_unavailable','alerts_not_ready','recipient_not_configured','alerts_disabled','check_in_progress','smtp_delivery_failed'} else 'check_failed'
            with connection() as c:
                if recipient_email:
                    c.execute('UPDATE alert_subscriptions SET last_error=? WHERE recipient_email=?',(safe,recipient_email))
                else:
                    c.execute('UPDATE alert_subscriptions SET last_error=? WHERE enabled=1 AND consent_periodic_ai=1',(safe,))
            raise RuntimeError(safe) from exc
        finally:
            with self.lock: self.active_check=False

# Set by main to the bounded direct camera-frame function (not the HTTP endpoint).
get_frame: Callable[[],bytes] = lambda: (_ for _ in ()).throw(RuntimeError('camera_unavailable'))
service=AlertService()
