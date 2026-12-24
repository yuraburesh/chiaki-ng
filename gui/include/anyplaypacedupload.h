// AnyPlay 195: тіло запиту для перевірки інтернету на відправлення, яке віддає випадкові байти не швидше за задану
// швидкість. Так проба схожа на сам ефір і не забиває канал гравця, коли гра вже йде.
#ifndef ANYPLAYPACEDUPLOAD_H
#define ANYPLAYPACEDUPLOAD_H

#include <QElapsedTimer>
#include <QIODevice>
#include <QRandomGenerator>
#include <QTimer>

#include <cstring>

class AnyPlayPacedUpload : public QIODevice
{
public:
	AnyPlayPacedUpload(qint64 bytes, int kbps, QObject *parent = nullptr) : QIODevice(parent), total_(bytes), kbps_(kbps)
	{
		open(QIODevice::ReadOnly | QIODevice::Unbuffered);
		connect(&timer_, &QTimer::timeout, this, [this]() {
			if(sent_ >= total_)
				timer_.stop();
			else if(allowed() > 0)
				emit readyRead();
		});
		timer_.setTimerType(Qt::PreciseTimer);
		timer_.start(10);
	}
	bool isSequential() const override { return true; }
	bool atEnd() const override { return sent_ >= total_; }
	qint64 sentBytes() const { return sent_; }                                  // віддано мережі
	qint64 sentMs() const { return clock_.isValid() ? clock_.elapsed() : 0; }   // від першого байта
	qint64 bytesAvailable() const override { return qMax<qint64>(0, allowed()); }

protected:
	qint64 readData(char *data, qint64 max) override
	{
		if(sent_ >= total_)
			return -1;
		if(!clock_.isValid())
			clock_.start();   // рахуємо від першого читання: до нього ще йде з'єднання й шифрування
		const qint64 n = qMin(max, allowed());
		if(n <= 0)
			return 0;
		for(qint64 i = 0; i < n; i += 4)
		{
			const quint32 x = QRandomGenerator::global()->generate();
			memcpy(data + i, &x, static_cast<size_t>(qMin<qint64>(4, n - i)));
		}
		sent_ += n;
		return n;
	}
	qint64 writeData(const char *, qint64) override { return -1; }

private:
	// скільки вже можна віддати; після затримки мережі пропущене не наздоганяємо сплеском, більшим за 50 мс потоку
	qint64 allowed() const
	{
		if(sent_ >= total_)
			return 0;
		const qint64 burst = qMax<qint64>(4096, static_cast<qint64>(kbps_) * 50 / 8);
		const qint64 due = clock_.isValid() ? clock_.elapsed() * kbps_ / 8 + burst / 5 - sent_ : burst / 5;
		return qBound<qint64>(0, qMin(due, burst), total_ - sent_);
	}

	qint64 total_, sent_ = 0;
	int kbps_;
	QElapsedTimer clock_;
	QTimer timer_;
};

#endif
