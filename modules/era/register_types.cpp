#include "register_types.h"

#include "era_erb_session.h"
#include "era_mod_sandbox.h"
#include "core/object/class_db.h"

void initialize_era_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(EraErbSession);
		GDREGISTER_CLASS(EraModSandbox);
	}
}

void uninitialize_era_module(ModuleInitializationLevel p_level) {
}
