//
//  Generated file. Do not edit.
//

// clang-format off

#include "generated_plugin_registrant.h"

#include <app_brand_kit/app_brand_kit_plugin.h>

void fl_register_plugins(FlPluginRegistry* registry) {
  g_autoptr(FlPluginRegistrar) app_brand_kit_registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry, "AppBrandKitPlugin");
  app_brand_kit_plugin_register_with_registrar(app_brand_kit_registrar);
}
