// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef int pa2_t[2];
  typedef int da_t[];

  initial begin
    // Braces forming an element of a fixed-size or dynamic array type beside other items
    begin
      pa2_t r[$];
      r = {{4, 5}, pa2_t'{6, 7}};
    end
    begin
      pa2_t r[$];
      r = {pa2_t'{6, 7}, {4, 5}};
    end
    begin
      pa2_t r[$];
      r = {{4, 5}, {8, 9}};
    end
    begin
      pa2_t r[];
      r = {{4, 5}, pa2_t'{6, 7}};
    end
    begin
      pa2_t r[];
      r = {pa2_t'{6, 7}, {4, 5}};
    end
    begin
      pa2_t r[];
      r = {{4, 5}, {8, 9}};
    end
    begin
      da_t r[$];
      r = {{4, 5}, da_t'{6}};
    end
    begin
      da_t r[$];
      r = {da_t'{6}, {4, 5}};
    end
    begin
      da_t r[$];
      r = {{4, 5}, {7, 8}};
    end
    begin
      da_t r[];
      r = {{4, 5}, da_t'{6}};
    end
    begin
      da_t r[];
      r = {da_t'{6}, {4, 5}};
    end
    begin
      da_t r[];
      r = {{4, 5}, {7, 8}};
    end
    // The only item, braces holding arrays of the elements
    begin
      typedef int p2[1:0];
      p2 m[3:2];
      p2 r[$];
      r = {{m}};
    end
    begin
      da_t dm[2];
      da_t r[$];
      r = {{dm}};
    end
    begin
      typedef int iq_t[$];
      iq_t qq[$];
      iq_t r[$];
      r = {{qq}};
    end
    // Braces of an array that is neither an element nor an array of the elements
    begin
      typedef int p2[1:0];
      int fa3[2][3];
      p2 qe[$];
      qe = {{fa3}, p2'{5, 6}};
    end
    // Braces of an array, or of an element, as the only item for a fixed-size element
    begin
      typedef int p2[1:0];
      int fa[2];
      p2 qe[$];
      p2 de[];
      qe = {{fa}};
      de = {{fa}};
      qe = {{p2'{5, 6}}};
      de = {{p2'{5, 6}}};
    end
    // Braces holding only braces of arrays of the elements, which form an element
    begin
      typedef int iq_t[$];
      iq_t qq[$];
      iq_t r[$];
      r = {{{qq}}, iq_t'{6}};
    end
    begin
      typedef int p2[1:0];
      p2 m[2];
      p2 r[$];
      r = {{{m}}, p2'{5, 6}};
    end
  end
endmodule
