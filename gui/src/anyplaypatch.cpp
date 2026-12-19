#include "anyplaypatch.h"
#include "anyplayi18n.h"
#include "anyplayupdater.h"   // AnyPlayBuildNumber

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QResource>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

#include <openssl/evp.h>

#if defined(Q_OS_WIN)
#include <windows.h>
#else
#include <cerrno>
#include <csignal>
#include <unistd.h>
#endif

namespace
{
// Публічна частина ключа керівника (той самий ключ, яким підписуються оновлення бота; PUBLISHER_KEYS у selfupdate.py)
#ifdef ANYPLAY_PATCH_TEST_KEY
const char *const PUBLISHER_KEY = ANYPLAY_PATCH_TEST_KEY;   // лише для перевірок поза збіркою
#else
const char *const PUBLISHER_KEY = "QdZqwTPJNqp3Rs9kS7q7QhiYGhRmGxuZ9m3ZsqrTsKo=";
#endif
const char *const SIGN_CONTEXT = "anyplay-app-patch-v1\n";
// Гілка anyplay-patch: її не збирає жоден workflow, а raw.githubusercontent.com віддає файли одразу після push
const char *const MANIFEST_BASE = "https://raw.githubusercontent.com/yuraburesh/chiaki-ng/anyplay-patch/desktop/";
const char *const URL_PREFIX_RAW = "https://raw.githubusercontent.com/yuraburesh/chiaki-ng/";
const char *const URL_PREFIX_GH = "https://github.com/yuraburesh/chiaki-ng/";

const char *const K_MANIFEST = "anyplay/patch/manifest";   // JSON встановленого опису
const char *const K_FILE = "anyplay/patch/file";
const char *const K_BAD = "anyplay/patch/bad";             // SHA-256 файлу, який зламав запуск: більше не підключаємо
const char *const K_TRYING = "anyplay/patch/trying";       // скільки запусків поспіль не дожили до 30 секунд з цим файлом
const char *const WAIT_ENV = "ANYPLAY_WAIT_PID";

int g_active = 0;
QString g_root;       // «/ap-patch/188-2» — куди підключено файл
QString g_sha;

bool verifySignature(const QByteArray &msg, const QByteArray &sig)
{
	const QByteArray key = QByteArray::fromBase64(PUBLISHER_KEY);
	if(key.size() != 32 || sig.size() != 64)
		return false;
	EVP_PKEY *pk = EVP_PKEY_new_raw_public_key(EVP_PKEY_ED25519, nullptr,
		reinterpret_cast<const unsigned char *>(key.constData()), size_t(key.size()));
	if(!pk)
		return false;
	bool ok = false;
	if(EVP_MD_CTX *ctx = EVP_MD_CTX_new())
	{
		ok = EVP_DigestVerifyInit(ctx, nullptr, nullptr, nullptr, pk) == 1
			&& EVP_DigestVerify(ctx, reinterpret_cast<const unsigned char *>(sig.constData()), size_t(sig.size()),
			                    reinterpret_cast<const unsigned char *>(msg.constData()), size_t(msg.size())) == 1;
		EVP_MD_CTX_free(ctx);
	}
	EVP_PKEY_free(pk);
	return ok;
}

bool fromJson(const QJsonObject &o, AnyPlayPatch::Manifest *m)
{
	static const QRegularExpression hex(QStringLiteral("^[0-9a-f]{64}$"));
	m->base = o.value(QStringLiteral("base")).toInt();
	m->level = o.value(QStringLiteral("level")).toInt();
	m->url = o.value(QStringLiteral("url")).toString();
	m->sha256 = o.value(QStringLiteral("sha256")).toString().toLower();
	m->size = o.value(QStringLiteral("size")).toVariant().toLongLong();
	const QString lang = AnyPlayI18n::instance()->language();
	m->notes = o.value(QStringLiteral("notes_") + lang).toString();
	if(m->notes.isEmpty())
		m->notes = o.value(QStringLiteral("notes")).toString();
	m->notes = m->notes.trimmed();
	if(m->base != AnyPlayBuildNumber || m->level < 0)
		return false;
	if(m->level == 0)
		return true;
	return (m->url.startsWith(QLatin1String(URL_PREFIX_RAW)) || m->url.startsWith(QLatin1String(URL_PREFIX_GH)))
		&& hex.match(m->sha256).hasMatch() && m->size > 0 && m->size < 64 * 1024 * 1024;
}

QString patchDir()
{
	return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/patch");
}

QJsonObject installedJson()
{
	return QJsonDocument::fromJson(QSettings().value(QLatin1String(K_MANIFEST)).toByteArray()).object();
}

void clearTrying()
{
	QSettings s;
	s.remove(QLatin1String(K_TRYING));
	s.sync();
}
}

namespace AnyPlayPatch
{

QUrl manifestUrl()
{
	return QUrl(QLatin1String(MANIFEST_BASE) + QString::number(AnyPlayBuildNumber) + QStringLiteral(".json"));
}

bool parseSigned(const QByteArray &json, Manifest *out)
{
	const QJsonObject env = QJsonDocument::fromJson(json).object();
	const QByteArray msg = QByteArray::fromBase64(env.value(QStringLiteral("manifest")).toString().toLatin1());
	const QByteArray sig = QByteArray::fromBase64(env.value(QStringLiteral("signature")).toString().toLatin1());
	if(msg.isEmpty() || !verifySignature(QByteArray(SIGN_CONTEXT) + msg, sig))
		return false;
	return fromJson(QJsonDocument::fromJson(msg).object(), out);
}

bool install(const Manifest &m, const QByteArray &data)
{
	if(m.level <= 0 || data.size() != m.size
	   || QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex() != m.sha256.toLatin1())
		return false;
	QDir().mkpath(patchDir());
	const QString file = patchDir() + QStringLiteral("/AnyPlay-%1-%2.rcc").arg(m.base).arg(m.level);
	QSaveFile f(file);
	if(!f.open(QIODevice::WriteOnly) || f.write(data) != data.size() || !f.commit())
		return false;
	QJsonObject o;
	o[QStringLiteral("base")] = m.base;
	o[QStringLiteral("level")] = m.level;
	o[QStringLiteral("sha256")] = m.sha256;
	o[QStringLiteral("size")] = double(m.size);
	o[QStringLiteral("notes")] = m.notes;
	QSettings s;
	const QString old = s.value(QLatin1String(K_FILE)).toString();
	s.setValue(QLatin1String(K_MANIFEST), QJsonDocument(o).toJson(QJsonDocument::Compact));
	s.setValue(QLatin1String(K_FILE), file);
	s.remove(QLatin1String(K_TRYING));
	s.sync();
	// старі файли прибираємо (той, що зараз підключений, лишається до перезапуску)
	const QStringList names = QDir(patchDir()).entryList({ QStringLiteral("*.rcc") }, QDir::Files);
	for(const QString &n : names)
	{
		const QString p = patchDir() + QLatin1Char('/') + n;
		if(p != file && p != old && !(g_active && p == old))
			QFile::remove(p);
	}
	return true;
}

void uninstall()
{
	QSettings s;
	s.remove(QLatin1String(K_MANIFEST));
	s.remove(QLatin1String(K_FILE));
	s.remove(QLatin1String(K_TRYING));
	s.sync();
}

void mount()
{
	QSettings s;
	const QJsonObject o = installedJson();
	const int base = o.value(QStringLiteral("base")).toInt();
	const int level = o.value(QStringLiteral("level")).toInt();
	const QString sha = o.value(QStringLiteral("sha256")).toString();
	const QString file = s.value(QLatin1String(K_FILE)).toString();
	if(level <= 0 || file.isEmpty())
		return;
	if(base != AnyPlayBuildNumber)
	{
		// програму оновили повністю: швидке оновлення старої збірки вже не потрібне
		QFile::remove(file);
		uninstall();
		return;
	}
	if(s.value(QLatin1String(K_BAD)).toString() == sha)
		return;
	const int trying = s.value(QLatin1String(K_TRYING)).toInt();
	if(trying >= 2)
	{
		// двічі поспіль програма закрилась у перші секунди з цим оновленням — працюємо з вбудованими файлами
		qWarning() << "[anyplay-patch] швидке оновлення" << level << "вимкнено: програма падала після запуску";
		s.setValue(QLatin1String(K_BAD), sha);
		s.remove(QLatin1String(K_TRYING));
		return;
	}
	QFile f(file);
	if(!f.open(QIODevice::ReadOnly)
	   || QCryptographicHash::hash(f.readAll(), QCryptographicHash::Sha256).toHex() != sha.toLatin1())
	{
		qWarning() << "[anyplay-patch] файл швидкого оновлення пошкоджено, працюємо без нього";
		f.close();
		QFile::remove(file);
		uninstall();
		return;
	}
	f.close();
	const QString root = QStringLiteral("/ap-patch/%1-%2").arg(base).arg(level);
	if(!QResource::registerResource(file, root) || !QFile::exists(QLatin1Char(':') + root + QStringLiteral("/Main.qml")))
	{
		qWarning() << "[anyplay-patch] не вдалося підключити швидке оновлення" << level;
		return;
	}
	g_active = level;
	g_root = root;
	g_sha = sha;
	s.setValue(QLatin1String(K_TRYING), trying + 1);
	s.sync();
	QTimer::singleShot(30000, qApp, &clearTrying);
	QObject::connect(qApp, &QCoreApplication::aboutToQuit, &clearTrying);
	qInfo() << "[anyplay-patch] діє швидке оновлення" << versionText();
}

int activeLevel()
{
	return g_active;
}

int installedLevel()
{
	const QJsonObject o = installedJson();
	if(o.value(QStringLiteral("base")).toInt() != AnyPlayBuildNumber)
		return 0;
	if(QSettings().value(QLatin1String(K_BAD)).toString() == o.value(QStringLiteral("sha256")).toString())
		return g_active;   // зламане оновлення не рахуємо встановленим
	return o.value(QStringLiteral("level")).toInt();
}

QString installedNotes()
{
	return installedJson().value(QStringLiteral("notes")).toString();
}

QString versionText()
{
	return g_active > 0 ? QStringLiteral("%1.%2").arg(AnyPlayBuildNumber).arg(g_active) : QString::number(AnyPlayBuildNumber);
}

QUrl mainQml()
{
	if(g_active > 0)
		return QUrl(QStringLiteral("qrc:") + g_root + QStringLiteral("/Main.qml"));
	return QUrl(QStringLiteral("qrc:/Main.qml"));
}

QString i18nFile(const QString &lang)
{
	if(g_active > 0)
	{
		const QString p = QLatin1Char(':') + g_root + QStringLiteral("/i18n/%1.json").arg(lang);
		if(QFile::exists(p))
			return p;
	}
	return QStringLiteral(":/i18n/%1.json").arg(lang);
}

void markBroken()
{
	if(g_active <= 0)
		return;
	qWarning() << "[anyplay-patch] інтерфейс зі швидкого оновлення" << g_active << "не завантажився, повертаємось до вбудованого";
	QSettings s;
	s.setValue(QLatin1String(K_BAD), g_sha);
	s.remove(QLatin1String(K_TRYING));
	s.sync();
	g_active = 0;
	// переклади теж з вбудованих файлів
	AnyPlayI18n::instance()->reload();
}

bool relaunch()
{
	QProcess p;
	p.setProgram(QCoreApplication::applicationFilePath());
	p.setArguments(QCoreApplication::arguments().mid(1));
	p.setWorkingDirectory(QCoreApplication::applicationDirPath());
	QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
	env.insert(QLatin1String(WAIT_ENV), QString::number(QCoreApplication::applicationPid()));
	p.setProcessEnvironment(env);
	return p.startDetached();
}

void waitForPrevious()
{
	const qint64 pid = qEnvironmentVariableIntValue(WAIT_ENV);
	qunsetenv(WAIT_ENV);
	if(pid <= 0)
		return;
#if defined(Q_OS_WIN)
	if(HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, DWORD(pid)))
	{
		WaitForSingleObject(h, 15000);
		CloseHandle(h);
	}
#else
	for(int i = 0; i < 150; i++)
	{
		if(kill(pid_t(pid), 0) != 0 && errno == ESRCH)
			break;
		usleep(100 * 1000);
	}
#endif
}

}
