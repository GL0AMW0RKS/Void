#pragma once
struct DecimalTables {
    char leading[4295][5]{};
    char padded[1000][4]{};
    constexpr DecimalTables() {
        for (unsigned i=0;i<4295;++i) {
            unsigned length=1+(i>=10)+(i>=100)+(i>=1000);
            leading[i][4]=char(length);
            for (unsigned j=length,n=i;j;--j,n/=10)
                leading[i][j-1]=char('0'+n%10);
            if (i<1000) {
                for (unsigned j=3,n=i;j;--j,n/=10)
                    padded[i][j-1]=char('0'+n%10);
                padded[i][3]='\n';
            }
        }
    }
};
static constexpr DecimalTables decimal{};
