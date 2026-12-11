<?php

use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return view('welcome');
});

// Chính sách quyền riêng tư của app Dẫn Đường (link khai báo trên Google Play).
Route::view('/navigation/privacy', 'navigation.privacy');
