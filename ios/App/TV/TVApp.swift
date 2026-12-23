// AnyPlay для Apple TV: запуск програми (головний екран TVHomeViewController, гра TVGameViewController).
import UIKit

@main
final class TVAppDelegate: UIResponder, UIApplicationDelegate
{
	func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool
	{
		GamepadInput.shared.start()
		Quality.startWatching()
		I18n.ensure()
		return true
	}

	// Вікно створює сцена (TVSceneDelegate): з SDK tvOS 27 програма без сцен падає на старті
	func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration
	{
		let c = UISceneConfiguration(name: "Default", sessionRole: session.role)
		c.delegateClass = TVSceneDelegate.self
		return c
	}

	// програму закрили посеред гри — відпускаємо приставку одразу, щоб з іншого пристрою можна було підключитись
	func applicationWillTerminate(_ application: UIApplication)
	{
		TVGameViewController.active?.terminateNow()
	}
}

final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate
{
	var window: UIWindow?

	func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions)
	{
		guard let ws = scene as? UIWindowScene else { return }
		let w = UIWindow(windowScene: ws)
		w.rootViewController = TVHomeViewController()
		w.overrideUserInterfaceStyle = .dark
		w.makeKeyAndVisible()
		window = w
	}
}
