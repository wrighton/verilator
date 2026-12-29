// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define STRINGIFY(x) `"x`"
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reading a character or line of a file moves on in the file, also if nothing uses what was read
module t (
    input clk
);

  int cyc = 0;
  string name = {`STRINGIFY(`TEST_OBJ_DIR), "/data.txt"};
  int fd_char;
  int fd_line;
  int fd_back;
  int x_char;
  int x_line;
  int x_back;
  string line;

  initial begin
    fd_char = $fopen(name, "w");
    $fwrite(fd_char, "abcd\nefgh\nijkl\n");
    $fclose(fd_char);
    fd_char = $fopen(name, "r");
    fd_line = $fopen(name, "r");
    fd_back = $fopen(name, "r");
    x_back = $fseek(fd_back, 4, 0);
  end

  always @(posedge clk) if (cyc == 1 || cyc == 2) x_char = $fgetc(fd_char);
  always @(posedge clk) if (cyc == 1 || cyc == 2) x_line = $fgets(line, fd_line);
  always @(posedge clk) if (cyc == 1) x_back = $ungetc("z", fd_back);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5) begin
      `checkd($ftell(fd_char), 2);
      `checkd($ftell(fd_line), 10);
      `checkd($fgetc(fd_back), "z");
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
