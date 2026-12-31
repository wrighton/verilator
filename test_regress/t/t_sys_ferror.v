// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define STRINGIFY(x) `"x`"
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam string TEXT = "No such file or directory";
  int fd;
  string text;
  bit [7:0] byte_text;
  bit [31:0] word;
  bit [59:0] quad;
  bit [99:0] wide;
  bit [639:0] line;
  bit [255:0] elems[2];
  bit [255:0] queue[$];

  initial begin
    queue.push_back('1);
    // Without an error the text is cleared (IEEE 1800-2023 21.3.7)
    fd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/ferror.txt"}, "w");
    text = "old";
    byte_text = '1;
    word = '1;
    quad = '1;
    wide = '1;
    line = '1;
    elems[1] = '1;
    `checkh($ferror(fd, text), 0);
    `checks(text, "");
    `checkh($ferror(fd, byte_text), 0);
    `checkh(byte_text, 0);
    `checkh($ferror(fd, word), 0);
    `checkh(word, 0);
    `checkh($ferror(fd, quad), 0);
    `checkh(quad, 0);
    `checkh($ferror(fd, wide), 0);
    `checkh(wide, 0);
    `checkh($ferror(fd, line), 0);
    `checkh(line, 0);
    `checkh($ferror(fd, elems[1]), 0);
    `checkh(elems[1], 0);
    `checkh($ferror(fd, queue[0]), 0);
    `checkh(queue[0], 0);
    $fclose(fd);

    // With one, it is that of the error
    fd = $fopen("DOES_NOT_EXIST", "r");
    line = '1;
    `checkh($ferror(fd, text), 2);
    `checks(text, TEXT);
    `checkh($ferror(fd, byte_text), 2);
    `checkh($ferror(fd, word), 2);
    `checkh($ferror(fd, line), 2);
    `checks($sformatf("%0s", line), TEXT);
    `checkh($ferror(fd, elems[1]), 2);
    `checkh(elems[1], "No such file or directory");
    `checkh($ferror(fd, queue[0]), 2);
    `checkh(queue[0], "No such file or directory");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
