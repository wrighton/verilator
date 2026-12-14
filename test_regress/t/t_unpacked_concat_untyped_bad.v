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
    int iq[$];
    bit sel;
    // An assignment pattern without a type in a conditional operand
    // Rejected with the existing errors for a pattern of this type
    iq = {sel ? '{1, 2} : '{3, 4}};
    iq = {sel ? iq_t'{1, 2} : '{3, 4}};
  end

  initial begin
    int r[$];
    pa_t pr[$];
    // A keyed pattern, not accepted, and one accepted with only a warning
    r = {'{int: 5}};
    pr = {'{8'h1, 8'h2}, 16'h0304};
  end

  initial begin
    // Not accepted, so not taken as a typed equivalent
    begin
      s_t r[$];
      r = {'{1, 2}, s_t'{8, 9}};
    end
    begin
      s_t r[$];
      r = {s_t'{8, 9}, '{1, 2}};
    end
    begin
      s_t r[$];
      r = {'{1, 2}, '{3, 4}};
    end
    begin
      s_t r[];
      r = {'{1, 2}, s_t'{8, 9}};
    end
    begin
      s_t r[];
      r = {s_t'{8, 9}, '{1, 2}};
    end
    begin
      s_t r[];
      r = {'{1, 2}, '{3, 4}};
    end
    begin
      pa2_t r[$];
      r = {'{4, 5}, pa2_t'{6, 7}};
    end
    begin
      pa2_t r[$];
      r = {pa2_t'{6, 7}, '{4, 5}};
    end
    begin
      pa2_t r[$];
      r = {'{4, 5}, '{8, 9}};
    end
    begin
      pa2_t r[];
      r = {'{4, 5}, pa2_t'{6, 7}};
    end
    begin
      pa2_t r[];
      r = {pa2_t'{6, 7}, '{4, 5}};
    end
    begin
      pa2_t r[];
      r = {'{4, 5}, '{8, 9}};
    end
    begin
      da_t r[$];
      r = {'{4, 5}, da_t'{6}};
    end
    begin
      da_t r[$];
      r = {da_t'{6}, '{4, 5}};
    end
    begin
      da_t r[$];
      r = {'{4, 5}, '{7, 8}};
    end
    begin
      da_t r[];
      r = {'{4, 5}, da_t'{6}};
    end
    begin
      da_t r[];
      r = {da_t'{6}, '{4, 5}};
    end
    begin
      da_t r[];
      r = {'{4, 5}, '{7, 8}};
    end
  end
endmodule
