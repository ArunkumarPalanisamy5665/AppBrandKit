Pod::Spec.new do |s|
  s.name             = 'app_brand_kit'
  s.version          = '1.0.0'
  s.summary          = 'Dynamic app icon, app name, and package name kit for Flutter.'
  s.description      = <<-DESC
Unified build-time and offline runtime branding kit for Flutter.
                       DESC
  s.homepage         = 'https://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'AppBrandKit' => 'dev@example.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
