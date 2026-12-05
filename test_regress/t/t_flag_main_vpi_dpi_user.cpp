// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

// Functions of an --exe source, called by the VPI library t_flag_main_vpi_dpi.cpp; their names
// begin like the model's and the runtime library's own

extern "C" int user_lib_fn();  // t_flag_main_vpi_dpi_lib.cpp, in an archive

extern "C" int Vtb_helper() { return 7 + user_lib_fn() - 42; }
int my_Vl_fn(int a) { return a * 11; }
