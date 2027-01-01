"""Send only the status and Actions URL to the configured mailbox."""
import os
import smtplib
import ssl
from email.message import EmailMessage

env = os.environ
msg = EmailMessage()
msg["From"] = msg["To"] = env["RELEASE_EMAIL"]
result = "심사 제출 완료" if env["RELEASE_RESULT"] == "success" else "확인 필요"
msg["Subject"] = f"말씨 {env['APP_VERSION']} 배포 결과 · {result}"
msg.set_content(f"""검증 {env['VERIFY_RESULT']}
Android {env['ANDROID_RESULT']}
iOS {env['IOS_RESULT']}
GitHub Release {env['RELEASE_RESULT']}

스토어 심사 승인 및 실제 공개 상태는 각 콘솔에서 확인해 주세요.
{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{env['GITHUB_RUN_ID']}
""")
with smtplib.SMTP_SSL("smtp.gmail.com", 465, timeout=30, context=ssl.create_default_context()) as smtp:
    smtp.login(env["RELEASE_EMAIL"], env["GMAIL_APP_PASSWORD"])
    smtp.send_message(msg)
