// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef enum {A, B, C} e_t;
  typedef struct {int a; int b;} s_t;
  typedef logic [1:0][7:0] pa_t;
  typedef struct packed {logic [7:0] a; logic [7:0] b;} ps_t;
  typedef int iq_t[$];
  typedef int pa2_t[2];
  typedef int da_t[];
  initial begin
    // Not accepted, so not taken as a typed equivalent
    begin
      int r[$];
      r = {'{4, 5}};
    end
    begin
      int r[];
      r = {'{4, 5}};
    end
    begin
      e_t r[$];
      r = {'{A, C}};
    end
    begin
      e_t r[];
      r = {'{A, C}};
    end
  end
endmodule
