Pod::Spec.new do |s|
  s.name             = 'app_brand_kit'
  s.version          = '1.0.0'
  s.summary          = 'Cross-platform build-time and runtime branding kit for Flutter.'
  s.description      = <<-DESC
Unified build-time and offline runtime app icon, app name, and package name management.
  DESC
  s.homepage         = 'https://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'app_brand_kit' => 'support@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.14'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
