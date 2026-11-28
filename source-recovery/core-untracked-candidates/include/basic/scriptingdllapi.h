/* -*- Mode: C++; tab-width: 4; indent-tabs-mode: nil; c-basic-offset: 4 -*- */
/*
 * This file is part of the LibreOffice project.
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 */
#pragma once

#include <basic/basicdllapi.h>
#include <config_features.h>

#if HAVE_FEATURE_SCRIPTING
#define BASIC_SCRIPTING_DLLPUBLIC BASIC_DLLPUBLIC
#else
#define BASIC_SCRIPTING_DLLPUBLIC
#endif

/* vim:set shiftwidth=4 softtabstop=4 expandtab: */
