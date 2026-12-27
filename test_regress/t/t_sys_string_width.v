// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: %m: got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define STRINGIFY(x) `"x`"
// verilog_format: on

// What system tasks write from characters has no bits beyond the width of the variable
module Check #(
    parameter int WIDTH = 1
);
  localparam int CHARS = (WIDTH + 7) / 8;
  logic [WIDTH-1:0] x;
  logic [WIDTH-1:0] copy;
  logic [WIDTH-1:0] due;
  logic [WIDTH-1:0] arr[2];

  function automatic logic [WIDTH-1:0] local_sformat(input string s);
    logic [WIDTH-1:0] z;
    $sformat(z, "%s", s);
    return z;
  endfunction

  // The width is an argument so as to be unknown, else the comparison may be taken as true
  function automatic void check_clean(input logic [WIDTH-1:0] value, input int width);
    /*verilator no_inline_task*/
    `checkh({8'd0, value} >> width, '0);
  endfunction

  task check(input string s);
    check_clean(x, WIDTH);
    copy = x;
    check_clean(copy, WIDTH);
    if (s.len() > CHARS) return;
    due = '0;
    for (int i = 0; i < s.len(); ++i) begin
      for (int j = 0; j < 8; ++j) begin
        if (8 * i + j < WIDTH) due[8*i+j] = s[s.len()-1-i][j];
      end
    end
    `checkh({8'd0, x}, {8'd0, due});
  endtask

  // The characters read from the file, starting with character 'from'
  function automatic logic [WIDTH-1:0] file_due(input int from);
    logic [CHARS*8-1:0] z;
    z = '0;
    for (int i = 0; i < CHARS; ++i) z[8*(CHARS-1-i)+:8] = 8'(8'h81 + from + i);
    return z[WIDTH-1:0];
  endfunction

  task run(input string filename);
    automatic string s = "\377";
    automatic int fd;
    for (int len = 1; len <= 13; ++len) begin
      x = '0;
      $sformat(x, "%s", s);
      check(s);
      x = '0;
      $swrite(x, "%s", s);
      check(s);
      x = local_sformat(s);
      check(s);
      s = {s, string'(8'(8'ha5 + len))};
    end
    fd = $fopen(filename, "rb");
    if (WIDTH % 8 == 0) begin
      `checkh($fgets(x, fd), CHARS);
      `checkh({8'd0, x}, {8'd0, file_due(0)});
    end else begin
      // How many characters it reads is not checked here
      void'($fgets(x, fd));
      check_clean(x, WIDTH);
    end
    $fclose(fd);
    fd = $fopen(filename, "rb");
    `checkh($fread(x, fd), CHARS);
    `checkh({8'd0, x}, {8'd0, file_due(0)});
    `checkh($fread(arr, fd), 2 * CHARS);
    `checkh({8'd0, arr[0]}, {8'd0, file_due(CHARS)});
    `checkh({8'd0, arr[1]}, {8'd0, file_due(2 * CHARS)});
    $fclose(fd);
  endtask
endmodule

module t;
  string filename;
  int fd;
  initial begin
    filename = {`STRINGIFY(`TEST_OBJ_DIR), "/chars.dat"};
    fd = $fopen(filename, "wb");
    for (int i = 0; i < 32; ++i) $fwrite(fd, "%c", 8'(8'h81 + i));
    $fclose(fd);
  end
  for (genvar w = 1; w <= 70; ++w) begin : gen_width
    Check #(.WIDTH(w)) check ();
    initial #w check.run(filename);
  end
  initial begin
    #100;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
