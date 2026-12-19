// AnyPlay 166: мова програми. Тексти в коді — українською (qsTr/tr), переклади — словники JSON у ресурсах
// (:/i18n/<мова>.json: «український текст» → переклад). Свій QTranslator: без lupdate/lrelease у збірці.
// Мова: вибір користувача (anyplay/lang) або «авто»: мова системи → якщо перекладу немає, мова за країною
// системи → англійська.
#pragma once

#include <QHash>
#include <QObject>
#include <QTranslator>
#include <QVariantList>

class AnyPlayTranslator : public QTranslator
{
public:
	QString translate(const char *context, const char *sourceText, const char *disambiguation = nullptr, int n = -1) const override;
	bool isEmpty() const override { return dict_.isEmpty(); }
	bool load(const QString &lang);
private:
	QHash<QString, QString> dict_;
};

class AnyPlayI18n : public QObject
{
	Q_OBJECT
	Q_PROPERTY(QString language READ language NOTIFY languageChanged)        // діюча: uk, en, de, es, pt, ru, pl
	Q_PROPERTY(QString choice READ choice NOTIFY languageChanged)            // вибір: auto або код мови
	Q_PROPERTY(QVariantList languages READ languages CONSTANT)               // [{code, name}] для списку

public:
	static AnyPlayI18n *instance();
	static void install();                       // на старті, до завантаження QML
	QString language() const { return lang_; }
	QString choice() const;
	QVariantList languages() const;
	Q_INVOKABLE void setChoice(const QString &code);   // "auto" або код
	void reload() { apply(lang_); }              // 188: заново прочитати словник (швидке оновлення вимкнулось)
	static QString detect();                     // авто: система → країна → en

signals:
	void languageChanged();

private:
	explicit AnyPlayI18n(QObject *parent = nullptr) : QObject(parent) {}
	void apply(const QString &lang);
	QString lang_ = QStringLiteral("uk");
	AnyPlayTranslator *tr_ = nullptr;
};
