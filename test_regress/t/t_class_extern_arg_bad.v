// DESCRIPTION: Verilator: Out-of-block task with an argument but no prototype
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Base1;
endclass

task Base1::noproto(int a);  // <--- Error: Missing prototype
endtask

module t;
endmodule
