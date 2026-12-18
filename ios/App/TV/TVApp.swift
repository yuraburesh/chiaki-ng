// AnyPlay для Apple TV: запуск програми. Головний екран — TVHomeViewController, гра — TVGameViewController.
import UIKit

@main
final class TVAppDelegate: UIResponder, UIApplicationDelegate
{
	var window: UIWindow?

	func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool
	{
		GamepadInput.shared.start()
		Quality.startWatching()
		I18n.ensure()
		let w = UIWindow(frame: UIScreen.main.bounds)
		w.rootViewController = TVHomeViewController()
		w.overrideUserInterfaceStyle = .dark
		w.makeKeyAndVisible()
		window = w
		return true
	}

	// програму закрили посеред гри — відпускаємо приставку одразу, щоб з іншого пристрою можна було підключитись
	func applicationWillTerminate(_ application: UIApplication)
	{
		TVGameViewController.active?.terminateNow()
	}
}
