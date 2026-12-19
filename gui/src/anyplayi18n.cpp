#include "anyplayi18n.h"
#include "anyplaypatch.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSettings>
#include <QVariantMap>

static const char *const kLangs[][2] = {
	{ "uk", "Українська" }, { "en", "English" }, { "de", "Deutsch" }, { "es", "Español" },
	{ "pt", "Português" }, { "pl", "Polski" }, { "ru", "Русский" },
};

QString AnyPlayTranslator::translate(const char *, const char *sourceText, const char *, int) const
{
	if(!sourceText || dict_.isEmpty())
		return QString();
	const auto it = dict_.constFind(QString::fromUtf8(sourceText));
	return it == dict_.constEnd() ? QString() : it.value();
}

bool AnyPlayTranslator::load(const QString &lang)
{
	dict_.clear();
	QFile f(AnyPlayPatch::i18nFile(lang));   // 188: зі швидкого оновлення, якщо воно діє
	if(!f.open(QIODevice::ReadOnly))
		return false;
	const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
	dict_.reserve(o.size());
	for(auto it = o.begin(); it != o.end(); ++it)
	{
		const QString v = it.value().toString();
		if(!v.isEmpty())
			dict_.insert(it.key(), v);
	}
	return true;
}

AnyPlayI18n *AnyPlayI18n::instance()
{
	static AnyPlayI18n *me = new AnyPlayI18n(QCoreApplication::instance());
	return me;
}

static bool supported(const QString &code)
{
	for(const auto &l : kLangs)
		if(code == QLatin1String(l[0]))
			return true;
	return false;
}

QString AnyPlayI18n::detect()
{
	const QLocale sys = QLocale::system();
	// 1) мови системи по черзі (uk-UA, de-AT, …)
	for(const QString &tag : sys.uiLanguages())
	{
		const QString code = tag.section(QLatin1Char('-'), 0, 0).section(QLatin1Char('_'), 0, 0).toLower();
		if(supported(code))
			return code;
	}
	// 2) перекладу немає — мова за країною (регіон системи)
	switch(sys.territory())
	{
	case QLocale::Ukraine: return QStringLiteral("uk");
	case QLocale::Poland: return QStringLiteral("pl");
	case QLocale::Germany: case QLocale::Austria: case QLocale::Switzerland: case QLocale::Liechtenstein: case QLocale::Luxembourg:
		return QStringLiteral("de");
	case QLocale::Spain: case QLocale::Mexico: case QLocale::Argentina: case QLocale::Colombia: case QLocale::Chile: case QLocale::Peru:
	case QLocale::Venezuela: case QLocale::Ecuador: case QLocale::Uruguay: case QLocale::Paraguay: case QLocale::Bolivia:
	case QLocale::CostaRica: case QLocale::Cuba: case QLocale::DominicanRepublic: case QLocale::Guatemala: case QLocale::Honduras:
	case QLocale::Nicaragua: case QLocale::Panama: case QLocale::ElSalvador: case QLocale::PuertoRico:
		return QStringLiteral("es");
	case QLocale::Portugal: case QLocale::Brazil: case QLocale::Angola: case QLocale::Mozambique:
		return QStringLiteral("pt");
	case QLocale::Russia: case QLocale::Belarus: case QLocale::Kazakhstan: case QLocale::Kyrgyzstan:
		return QStringLiteral("ru");
	default:
		return QStringLiteral("en");
	}
}

QString AnyPlayI18n::choice() const
{
	const QString c = QSettings().value(QStringLiteral("anyplay/lang"), QStringLiteral("auto")).toString();
	return c == QLatin1String("auto") || supported(c) ? c : QStringLiteral("auto");
}

QVariantList AnyPlayI18n::languages() const
{
	QVariantList out;
	for(const auto &l : kLangs)
		out.append(QVariantMap{ { "code", QString::fromLatin1(l[0]) }, { "name", QString::fromUtf8(l[1]) } });
	return out;
}

void AnyPlayI18n::apply(const QString &lang)
{
	if(!tr_)
	{
		tr_ = new AnyPlayTranslator();
		QCoreApplication::installTranslator(tr_);
	}
	// українська — мова самих текстів: словник не потрібен
	if(lang == QLatin1String("uk"))
		tr_->load(QStringLiteral("none"));
	else if(!tr_->load(lang))
		tr_->load(QStringLiteral("en"));
	lang_ = lang;
	QLocale::setDefault(QLocale(lang));
}

void AnyPlayI18n::install()
{
	AnyPlayI18n *me = instance();
	const QString c = me->choice();
	me->apply(c == QLatin1String("auto") ? detect() : c);
}

void AnyPlayI18n::setChoice(const QString &code)
{
	const QString c = code == QLatin1String("auto") || supported(code) ? code : QStringLiteral("auto");
	QSettings().setValue(QStringLiteral("anyplay/lang"), c);
	const QString lang = c == QLatin1String("auto") ? detect() : c;
	if(lang == lang_)
	{
		emit languageChanged();
		return;
	}
	// заміна перекладача: QCoreApplication надсилає LanguageChange, QML перекладається через engine->retranslate()
	QCoreApplication::removeTranslator(tr_);
	apply(lang);
	QCoreApplication::removeTranslator(tr_);
	QCoreApplication::installTranslator(tr_);
	emit languageChanged();
}
