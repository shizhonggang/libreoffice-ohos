@echo off
set src=../lp_MDO.c ../shared/commonlib.c ../shared/mmio.c ../shared/myblas.c ../ini.c ../colamd/colamd.c ../lp_rlp.c ../lp_crash.c ../bfp/bfp_LUSOL/lp_LUSOL.c ../bfp/bfp_LUSOL/LUSOL/lusol.c ../lp_Hash.c ../lp_lib.c ../lp_wlp.c ../lp_matrix.c ../lp_mipbb.c ../lp_MPS.c ../lp_params.c ../lp_presolve.c ../lp_price.c ../lp_pricePSE.c ../lp_report.c ../lp_scale.c ../lp_simplex.c ../lp_SOS.c ../lp_utils.c ../yacc_read.c
cl /c -I.. -I../shared -I../bfp -I../bfp/bfp_LUSOL -I../bfp/bfp_LUSOL/LUSOL -I../colamd %SOLARINC% %RUNTIME_FLAG% /O1 /Gy /Gw /Zp8 /Gz -DWIN32 -D_CRT_SECURE_NO_DEPRECATE -D_CRT_NONSTDC_NO_DEPRECATE -DYY_NEVER_INTERACTIVE -DPARSER_LP -DINVERSE_ACTIVE=INVERSE_LUSOL -DRoleIsExternalInvEngine %src%
if errorlevel 1 exit /b 1
lib /nologo /out:lpsolve55_static.lib lp_MDO.obj commonlib.obj mmio.obj myblas.obj ini.obj colamd.obj lp_rlp.obj lp_crash.obj lp_LUSOL.obj lusol.obj lp_Hash.obj lp_lib.obj lp_wlp.obj lp_matrix.obj lp_mipbb.obj lp_MPS.obj lp_params.obj lp_presolve.obj lp_price.obj lp_pricePSE.obj lp_report.obj lp_scale.obj lp_simplex.obj lp_SOS.obj lp_utils.obj yacc_read.obj
exit /b %errorlevel%
