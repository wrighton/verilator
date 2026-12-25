// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Without optimization, a read-modify-write of a part of an element selects from the value of an
// element that is out of range, a constructed array

module t;
  typedef struct {
    logic [39:0] field;
    int number;
  } struct_t;

  logic [4:0][7:0] packed_grid[5][5];
  logic [4:0] bit_grid[5][5];
  logic [98:0] wide_grid[5][5];
  logic [39:0] row[5];
  struct_t structs[5];
  int i;
  int j;
  int k;

  task automatic init();
    foreach (packed_grid[a, b]) begin
      packed_grid[a][b] = 40'h01_02_03_04_05;
      bit_grid[a][b] = 5'b00100;
      wide_grid[a][b] = 99'h3_02030405_06070809_0a0b0c0d;
    end
    foreach (row[a]) begin
      row[a] = 40'h01_02_03_04_05;
      structs[a].field = 40'h01_02_03_04_05;
      structs[a].number = a;
    end
  endtask

  task automatic modify();
    packed_grid[i][j][k] += 9;
    bit_grid[i][j][k]++;
    wide_grid[i][j][k*8+:8] += 9;
    row[i][j*8+:8] += 9;
    structs[i].field[j*8+:8] += 9;
  endtask

  // Only the element at i and j changes, if it is in range
  task automatic check();
    foreach (packed_grid[a, b]) begin
      automatic bit hit = a == i && b == j;
      `checkh(packed_grid[a][b], hit ? 40'h01_0b_03_04_05 : 40'h01_02_03_04_05);
      `checkh(bit_grid[a][b], hit ? 5'b01100 : 5'b00100);
      `checkh(wide_grid[a][b],
              hit ? 99'h3_02030405_06070809_130b0c0d : 99'h3_02030405_06070809_0a0b0c0d);
    end
    foreach (row[a]) begin
      `checkh(row[a], a == i && j < 5 ? 40'h01_02_0c_04_05 : 40'h01_02_03_04_05);
      `checkh(structs[a].field, a == i && j < 5 ? 40'h01_02_0c_04_05 : 40'h01_02_03_04_05);
      `checkh(structs[a].number, a);
    end
  endtask

  initial begin
    // In range
    init();
    i = 1;
    j = 2;
    k = 3;
    modify();
    check();
    // First index out of range
    init();
    i = 5;
    modify();
    check();
    // Second index out of range
    init();
    i = 1;
    j = 6;
    modify();
    check();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
