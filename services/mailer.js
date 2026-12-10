// Sends emails (password reset codes) through any SMTP account, e.g. Gmail.
// Settings come from gym_api\.env - see env_email_example.txt.
// If email is not set up yet, the code is written to the server log instead
// (gym_api\server_log.txt) so the gym admin can read it to the member.

let transporter = null;

function nodemailerInstalled() {
  try {
    require.resolve('nodemailer');
    return true;
  } catch (_) {
    return false;
  }
}

function isMailConfigured() {
  return Boolean(process.env.SMTP_HOST && process.env.SMTP_USER && process.env.SMTP_PASS) && nodemailerInstalled();
}

function getTransporter() {
  if (!transporter) {
    const nodemailer = require('nodemailer');
    const port = Number(process.env.SMTP_PORT || 587);
    transporter = nodemailer.createTransport({
      host: process.env.SMTP_HOST,
      port,
      secure: port === 465, // 465 = SSL, 587 = STARTTLS
      auth: { user: process.env.SMTP_USER, pass: process.env.SMTP_PASS },
    });
  }
  return transporter;
}

async function sendResetCode(to, name, code, minutes) {
  const gym = process.env.GYM_NAME || 'Gym Manager';
  await getTransporter().sendMail({
    from: process.env.MAIL_FROM || `"${gym}" <${process.env.SMTP_USER}>`,
    to,
    subject: `${gym}: your password reset code`,
    text:
      `Hi ${name},\n\nYour password reset code is: ${code}\n\n` +
      `It is valid for ${minutes} minutes. If you did not ask to reset your password, ignore this email.\n\n${gym}`,
    html:
      `<p>Hi ${name},</p><p>Your password reset code is:</p>` +
      `<p style="font-size:28px;font-weight:bold;letter-spacing:6px">${code}</p>` +
      `<p>It is valid for ${minutes} minutes. If you did not ask to reset your password, ignore this email.</p><p>${gym}</p>`,
  });
}

module.exports = { isMailConfigured, sendResetCode };
